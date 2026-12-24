; p2i_espst: fourteen late writers of the stack pointer, then a page fault or a limit fault: the pointer that the handler goes back to (espst). The
; words demanded are a real Intel processor's (i5, /dev/kvm).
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
; lv1_e2: an ESP writer, then a fault; made by pm47/lv/1/gen5.py 502 600; words of wrong cases only
    jmp near body
CURB equ 0x21000
NEXTA equ 0x21004
EXPS equ 0x21008
EXPI equ 0x2100C
CASEN equ 0x21010
BADS equ 0x21014
KSTK equ 0x23000
fnr: ret
hirq: iretd
hf: mov eax, esp                            ; error code, EIP, CS, EFLAGS
    mov ecx, [esp + 4]
    mov edi, esp
    mov esp, KSTK
    add eax, 16
    sub eax, esi
    sub eax, [EXPS]
    sub ecx, [EXPI]
    mov edx, eax
    or edx, ecx
    jnz short .bad
.go: jmp dword [NEXTA]
.bad: inc dword [BADS]
    mov edx, [CASEN]
    shl edx, 16
    and eax, 0xFFF
    or edx, eax
    or ecx, ecx
    jz short .e
    or edx, 0x8000
.e: mov eax, edx
    out DATA_PORT, eax
    jmp short .go
hnf: mov eax, 0xBAD0
    out DATA_PORT, eax
    jmp dword [NEXTA]
pre: ; EAX = the expected ESP relative to the block, EDX = the faulting instruction, ECX: 1 = the pointers' line in the cache, 2 = [esi + 20] too
    pop dword [KSTK]
    mov [EXPS], eax
    mov [EXPI], edx
    inc dword [CASEN]
    add esi, 0x200
    cmp esi, 0x4C000
    jb short .a
    mov esi, 0x40000
.a: lea eax, [esi + 0x1A0]
    mov [esi + 0x178], eax
    mov dword [esi + 0x174], 0x14
    mov dword [esi + 0x17C], -0x18
    mov [esi + 0x1C0], eax
    mov [esi + 0x1C4], eax
    test cl, 1
    jz short .b
    mov eax, [esi + 0x178]
.b: test cl, 2
    jz short .c
    mov eax, [esi + 0x20]
    mov eax, [esi + 0x90]
.c: test cl, 4
    jz short .d
    mov eax, [0x7E040]
.d: lea esp, [esi + 0x1C0]
    lea edx, [esi + 0x1A0]
    lea ebp, [esi + 0x1B0]
    mov eax, 0x11223344
    mov ebx, 0x55667788
    mov ecx, 10
.w: dec ecx
    jnz short .w
    jmp dword [KSTK]
align 8
g2:
    dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10
    DESC 0, 0x3FFFF, 0x93, 0x4              ; 18 data up to 3FFFFh
g2e:
g2d: dw g2e - g2 - 1
    dd CODE_BASE + g2
%macro SETG 2
    mov dword [CODE_BASE + idt + %1 * 8], 0x00080000 | (%2 - $$)
    mov dword [CODE_BASE + idt + %1 * 8 + 4], 0x00008E00
%endmacro
body:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, KSTK
    SETG 12, hf
    SETG 13, hf
    SETG 14, hf
    SETG 32, hirq
    lgdt [cs:g2d]
    mov ax, 0x18
    mov fs, ax
    mov dword [PTAB + 0x7F * 4], 0
    mov eax, cr3
    mov cr3, eax
    fninit
    fld1
    xor eax, eax
    mov [CASEN], eax
    mov [BADS], eax
    mov esi, 0x40000
    BEGIN
    mov dword [NEXTA], N0
    mov eax, 0x1A4
    mov edx, F0
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    pop eax
F0: add [fs:esi + 0x20], ebx
    pop ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N0:                                        ; movmp, rmgp, pop ecx
    mov dword [NEXTA], N1
    mov eax, 0x1A0
    mov edx, F1
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F1: xchg ebx, [0x7F040]
    add esp, 4
    inc ecx
    jmp near hnf
N1:                                        ; movm, xpf, add esp, 4
    mov dword [NEXTA], N2
    mov eax, 0x1A8
    mov edx, F2
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0x30]
    add esp, [esi + 0x17C]
F2: xchg ebx, [0x7F040]
    cmp ecx, ebx
    mov ecx, [esi + 0x90]
    jmp near hnf
N2:                                        ; addm, xpf, cmp ecx, ebx
    mov dword [NEXTA], N3
    mov eax, 0x1A0
    mov edx, F3
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0x30]
    mov sp, [esi + 0x178]
F3: mov [fs:esi + 0x20], ebx
    ret
    mov ecx, [esi + 0x24]
    jmp near hnf
N3:                                        ; mov16, stgp, ret
    mov dword [NEXTA], N4
    mov eax, 0x1A4
    mov edx, F4
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    pop eax
F4: mov ebx, [0x7EFFE]
    push ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N4:                                        ; movmp, pfx, push ecx
    mov dword [NEXTA], N5
    mov eax, 0x1A0
    mov edx, F5
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F5: mov [fs:esi + 0x20], ebx
    pop ecx
    cmp ecx, ebx
    jmp near hnf
N5:                                        ; movm, stgp, pop ecx
    mov dword [NEXTA], N6
    mov eax, 0x1A8
    mov edx, F6
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    add esp, [esi + 0x17C]
    nop
    nop
F6: mov ebx, [fs:esi + 0x20]
    cmp ecx, ebx
    fchs
    jmp near hnf
N6:                                        ; addm, gp, cmp ecx, ebx
    mov dword [NEXTA], N7
    mov eax, 0x1A4
    mov edx, F7
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F7: cmp ebx, [fs:esi + 0x24]
    mov esp, [esi + 0x17C]
    fchs
    jmp near hnf
N7:                                        ; movmp, gpa, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N8
    mov eax, 0x1A0
    mov edx, F8
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
F8: mov [0x7F040], ebx
    nop
    mov ecx, [esi + 0x24]
    jmp near hnf
N8:                                        ; movm, stpf, nop
    mov dword [NEXTA], N9
    mov eax, 0x1A8
    mov edx, F9
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
F9: xchg ebx, [0x7F040]
    nop
    ret
    jmp near hnf
N9:                                        ; addm, xpf, nop
    mov dword [NEXTA], N10
    mov eax, 0x1A0
    mov edx, F10
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F10: mov bx, [fs:esi + 0x20]
    mov ecx, [esi + 0x24]
    mov ecx, [esi + 0x24]
    jmp near hnf
N10:                                        ; movmm, gp16, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N11
    mov eax, 0x1A8
    mov edx, F11
    mov ecx, 1
    call near pre
    add esp, [esi + 0x17C]
F11: cmp ebx, [fs:esi + 0x24]
    inc ecx
    push ecx
    jmp near hnf
N11:                                        ; addm, gpa, inc ecx
    mov dword [NEXTA], N12
    mov eax, 0x19C
    mov edx, F12
    mov ecx, 5
    call near pre
    mov esp, [esi + 0x178]
    push eax
F12: imul ebx, [0x7F040]
    nop
    jmp short N12
    jmp near hnf
N12:                                        ; movmu, imf, nop
    mov dword [NEXTA], N13
    mov eax, 0x1A4
    mov edx, F13
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F13: mov ebx, [0x7EFFE]
    mov esp, [esi + 0x17C]
    mov ecx, [esi + 0x90]
    jmp near hnf
N13:                                        ; movmp, pfx, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N14
    mov eax, 0x1A0
    mov edx, F14
    mov ecx, 6
    call near pre
    mov sp, [esi + 0x178]
    nop
F14: mov bx, [fs:esi + 0x20]
    cmp ecx, ebx
    mov [esi + 0x28], ecx
    jmp near hnf
N14:                                        ; mov16, gp16, cmp ecx, ebx
    mov dword [NEXTA], N15
    mov eax, 0x1A0
    mov edx, F15
    mov ecx, 5
    call near pre
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F15: fadd dword [fs:esi + 0x20]
    jmp short N15
    add esp, 4
    jmp near hnf
N15:                                        ; movmm, fgp, jmp short N@
    mov dword [NEXTA], N16
    mov eax, 0x1A0
    mov edx, F16
    mov ecx, 3
    call near pre
    nop
    mov esp, [esi + 0x178]
F16: mov ebx, [0x7F040]
    mov [esi + 0x28], ecx
    jmp short N16
    jmp near hnf
N16:                                        ; movm, pf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N17
    mov eax, 0x1A0
    mov edx, F17
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
F17: pop dword [0x7F040]
    mov [esi + 0x28], ecx
    inc ecx
    jmp near hnf
N17:                                        ; movm, popf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N18
    mov eax, 0x1A0
    mov edx, F18
    mov ecx, 4
    call near pre
    nop
    mov esp, [esi + 0x178]
    nop
F18: mov bx, [fs:esi + 0x20]
    ret
    nop
    jmp near hnf
N18:                                        ; movm, gp16, ret
    mov dword [NEXTA], N19
    mov eax, 0x1A8
    mov edx, F19
    mov ecx, 3
    call near pre
    push ecx
    pop ecx
    add esp, [esi + 0x17C]
F19: mov ebx, [0x7EFFE]
    nop
    pop ecx
    jmp near hnf
N19:                                        ; addm, pfx, nop
    mov dword [NEXTA], N20
    mov eax, 0x1AC
    mov edx, F20
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    sub esp, [esi + 0x174]
    nop
    nop
F20: jmp dword [0x7F040]
    push ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N20:                                        ; subm, jpf, push ecx
    mov dword [NEXTA], N21
    mov eax, 0x1A4
    mov edx, F21
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    pop eax
F21: movzx ebx, byte [0x7F041]
    cmp ecx, ebx
    mov esp, [esi + 0x17C]
    jmp near hnf
N21:                                        ; movmp, pfz, cmp ecx, ebx
    mov dword [NEXTA], N22
    mov eax, 0x19C
    mov edx, F22
    mov ecx, 3
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    push eax
F22: xchg ebx, [0x7F040]
    jmp short N22
    ret
    jmp near hnf
N22:                                        ; movmu, xpf, jmp short N@
    mov dword [NEXTA], N23
    mov eax, 0x1A8
    mov edx, F23
    mov ecx, 3
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    add esp, [esi + 0x17C]
    nop
F23: fld qword [0x7F040]
    ret
    cmp ecx, ebx
    jmp near hnf
N23:                                        ; addm, fqpf, ret
    mov dword [NEXTA], N24
    mov eax, 0x1A0
    mov edx, F24
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F24: imul ebx, [fs:esi + 0x20]
    pop ecx
    cmp ecx, ebx
    jmp near hnf
N24:                                        ; movmm, imgp, pop ecx
    mov dword [NEXTA], N25
    mov eax, 0x1A0
    mov edx, F25
    mov ecx, 7
    call near pre
    nop
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F25: mov bx, [fs:esi + 0x20]
    push ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N25:                                        ; movmm, gp16, push ecx
    mov dword [NEXTA], N26
    mov eax, 0x19C
    mov edx, F26
    mov ecx, 7
    call near pre
    nop
    mov esp, [esi + 0x178]
    push eax
F26: pop dword [0x7F040]
    add esp, 4
    cmp ecx, ebx
    jmp near hnf
N26:                                        ; movmu, popf, add esp, 4
    mov dword [NEXTA], N27
    mov eax, 0x1A0
    mov edx, F27
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F27: cmp ebx, [fs:esi + 0x24]
    jmp short N27
    mov ecx, [esi + 0x90]
    jmp near hnf
N27:                                        ; movm, gpa, jmp short N@
    mov dword [NEXTA], N28
    mov eax, 0x19C
    mov edx, F28
    mov ecx, 7
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    push eax
    nop
    nop
F28: imul ebx, [fs:esi + 0x20]
    mov [esi + 0x28], ecx
    nop
    jmp near hnf
N28:                                        ; movmu, imgp, mov [esi + 0x28], ecx
    mov dword [NEXTA], N29
    mov eax, 0x1A0
    mov edx, F29
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F29: jmp dword [0x7F040]
    add esp, 4
    pop ecx
    jmp near hnf
N29:                                        ; movm, jpf, add esp, 4
    mov dword [NEXTA], N30
    mov eax, 0x1AC
    mov edx, F30
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    sub esp, [esi + 0x174]
    nop
F30: imul ebx, [0x7F040]
    push ecx
    cmp ecx, ebx
    jmp near hnf
N30:                                        ; subm, imf, push ecx
    mov dword [NEXTA], N31
    mov eax, 0x1A0
    mov edx, F31
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
    nop
F31: xchg ebx, [0x7F040]
    mov ecx, [esi + 0x24]
    add esp, 4
    jmp near hnf
N31:                                        ; movmm, xpf, mov ecx, [esi + 0x24]
    BEGIN
    mov dword [NEXTA], N32
    mov eax, 0x1A0
    mov edx, F32
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
F32: mov bx, [fs:esi + 0x20]
    nop
    mov esp, [esi + 0x17C]
    jmp near hnf
N32:                                        ; mov16, gp16, nop
    mov dword [NEXTA], N33
    mov eax, 0x1A0
    mov edx, F33
    mov ecx, 7
    call near pre
    nop
    mov sp, [esi + 0x178]
F33: mov [fs:esi + 0x20], ebx
    ret
    mov ecx, [esi + 0x24]
    jmp near hnf
N33:                                        ; mov16, stgp, ret
    mov dword [NEXTA], N34
    mov eax, 0x19C
    mov edx, F34
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    push eax
F34: add [0x7F040], ebx
    nop
    add esp, 4
    jmp near hnf
N34:                                        ; movmu, rmpf, nop
    mov dword [NEXTA], N35
    mov eax, 0x1A8
    mov edx, F35
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
    nop
F35: imul ebx, [fs:esi + 0x20]
    add esp, 4
    inc ecx
    jmp near hnf
N35:                                        ; addm, imgp, add esp, 4
    mov dword [NEXTA], N36
    mov eax, 0x1A0
    mov edx, F36
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F36: fld dword [0x7F040]
    jmp short N36
    mov esp, [esi + 0x17C]
    jmp near hnf
N36:                                        ; movmm, fpf, jmp short N@
    mov dword [NEXTA], N37
    mov eax, 0x1AC
    mov edx, F37
    mov ecx, 7
    call near pre
    push ecx
    pop ecx
    sub esp, [esi + 0x174]
    nop
    nop
F37: push dword [0x7F040]
    mov ecx, [esi + 0x24]
    cmp ecx, ebx
    jmp near hnf
N37:                                        ; subm, pupf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N38
    mov eax, 0x1A0
    mov edx, F38
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F38: fadd dword [fs:esi + 0x20]
    mov [esi + 0x28], ecx
    push ecx
    jmp near hnf
N38:                                        ; movmm, fgp, mov [esi + 0x28], ecx
    mov dword [NEXTA], N39
    mov eax, 0x1A0
    mov edx, F39
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F39: fadd dword [fs:esi + 0x20]
    mov ecx, [esi + 0x24]
    jmp short N39
    jmp near hnf
N39:                                        ; movmm, fgp, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N40
    mov eax, 0x1AC
    mov edx, F40
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    sub esp, [esi + 0x174]
    nop
    nop
F40: mov bx, [fs:esi + 0x20]
    mov ecx, [esi + 0x90]
    mov ecx, [esi + 0x24]
    jmp near hnf
N40:                                        ; subm, gp16, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N41
    mov eax, 0x1A0
    mov edx, F41
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F41: imul ebx, [fs:esi + 0x20]
    mov ecx, [esi + 0x90]
    mov esp, [esi + 0x17C]
    jmp near hnf
N41:                                        ; movm, imgp, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N42
    mov eax, 0x1A4
    mov edx, F42
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    pop eax
F42: imul ebx, [fs:esi + 0x20]
    mov esp, [esi + 0x17C]
    pop ecx
    jmp near hnf
N42:                                        ; movmp, imgp, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N43
    mov eax, 0x19C
    mov edx, F43
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    push eax
F43: movzx ebx, byte [0x7F041]
    mov esp, [esi + 0x17C]
    push ecx
    jmp near hnf
N43:                                        ; movmu, pfz, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N44
    mov eax, 0x1A0
    mov edx, F44
    mov ecx, 4
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    nop
    nop
F44: movzx ebx, byte [0x7F041]
    inc ecx
    nop
    jmp near hnf
N44:                                        ; movm, pfz, inc ecx
    mov dword [NEXTA], N45
    mov eax, 0x1AC
    mov edx, F45
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    sub esp, [esi + 0x174]
    nop
F45: imul ebx, [0x7F040]
    mov [esi + 0x28], ecx
    cmp ecx, ebx
    jmp near hnf
N45:                                        ; subm, imf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N46
    mov eax, 0x1AC
    mov edx, F46
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    sub esp, [esi + 0x174]
    nop
F46: imul ebx, [0x7F040]
    nop
    mov esp, [esi + 0x17C]
    jmp near hnf
N46:                                        ; subm, imf, nop
    mov dword [NEXTA], N47
    mov eax, 0x19C
    mov edx, F47
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    push eax
F47: cmp ebx, [fs:esi + 0x24]
    inc ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N47:                                        ; movmu, gpa, inc ecx
    mov dword [NEXTA], N48
    mov eax, 0x1A4
    mov edx, F48
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    pop eax
    nop
F48: fld qword [0x7F040]
    mov esp, [esi + 0x17C]
    mov ecx, [esi + 0x24]
    jmp near hnf
N48:                                        ; movmp, fqpf, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N49
    mov eax, 0x1A8
    mov edx, F49
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    add esp, [esi + 0x17C]
    nop
F49: pop dword [0x7F040]
    nop
    jmp short N49
    jmp near hnf
N49:                                        ; addm, popf, nop
    mov dword [NEXTA], N50
    mov eax, 0x19C
    mov edx, F50
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    push eax
F50: xchg ebx, [0x7F040]
    mov ecx, [esi + 0x90]
    nop
    jmp near hnf
N50:                                        ; movmu, xpf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N51
    mov eax, 0x1A0
    mov edx, F51
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F51: push dword [fs:esi + 0x20]
    add esp, 4
    inc ecx
    jmp near hnf
N51:                                        ; movmm, pugp, add esp, 4
    mov dword [NEXTA], N52
    mov eax, 0x1A0
    mov edx, F52
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0x30]
    mov sp, [esi + 0x178]
    nop
F52: mov ebx, [0x7F040]
    ret
    mov ecx, [esi + 0x90]
    jmp near hnf
N52:                                        ; mov16, pf, ret
    mov dword [NEXTA], N53
    mov eax, 0x1A0
    mov edx, F53
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0xD0]
    mov sp, [esi + 0x178]
F53: cmp ebx, [fs:esi + 0x24]
    nop
    ret
    jmp near hnf
N53:                                        ; mov16, gpa, nop
    mov dword [NEXTA], N54
    mov eax, 0x1A0
    mov edx, F54
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
F54: mov ebx, [fs:esi + 0x20]
    ret
    nop
    jmp near hnf
N54:                                        ; movm, gp, ret
    mov dword [NEXTA], N55
    mov eax, 0x1A0
    mov edx, F55
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
F55: mov bx, [fs:esi + 0x20]
    jmp short N55
    add esp, 4
    jmp near hnf
N55:                                        ; mov16, gp16, jmp short N@
    mov dword [NEXTA], N56
    mov eax, 0x1AC
    mov edx, F56
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0x30]
    sub esp, [esi + 0x174]
    nop
    nop
F56: fadd dword [fs:esi + 0x20]
    mov ecx, [esi + 0x24]
    inc ecx
    jmp near hnf
N56:                                        ; subm, fgp, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N57
    mov eax, 0x1A0
    mov edx, F57
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov sp, [esi + 0x178]
F57: xchg ebx, [0x7F040]
    ret
    inc ecx
    jmp near hnf
N57:                                        ; mov16, xpf, ret
    mov dword [NEXTA], N58
    mov eax, 0x19C
    mov edx, F58
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    push eax
F58: add ebx, [0x7F040]
    fchs
    add esp, 4
    jmp near hnf
N58:                                        ; movmu, pfa, fchs
    mov dword [NEXTA], N59
    mov eax, 0x19C
    mov edx, F59
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    push eax
F59: add [0x7F040], ebx
    add esp, 4
    ret
    jmp near hnf
N59:                                        ; movmu, rmpf, add esp, 4
    mov dword [NEXTA], N60
    mov eax, 0x1A4
    mov edx, F60
    mov ecx, 3
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    pop eax
F60: mov ebx, [0x7EFFE]
    mov ecx, [esi + 0x90]
    add esp, 4
    jmp near hnf
N60:                                        ; movmp, pfx, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N61
    mov eax, 0x1A0
    mov edx, F61
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    mov sp, [esi + 0x178]
F61: add [0x7F040], ebx
    fchs
    cmp ecx, ebx
    jmp near hnf
N61:                                        ; mov16, rmpf, fchs
    mov dword [NEXTA], N62
    mov eax, 0x1A0
    mov edx, F62
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F62: fadd dword [fs:esi + 0x20]
    push ecx
    mov ecx, [esi + 0x24]
    jmp near hnf
N62:                                        ; movm, fgp, push ecx
    mov dword [NEXTA], N63
    mov eax, 0x1A0
    mov edx, F63
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F63: mov ebx, [0x7EFFE]
    mov ecx, [esi + 0x90]
    jmp short N63
    jmp near hnf
N63:                                        ; movmm, pfx, mov ecx, [esi + 0x90]
    BEGIN
    mov dword [NEXTA], N64
    mov eax, 0x19C
    mov edx, F64
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    push eax
F64: mov [0x7F040], ebx
    add esp, 4
    pop ecx
    jmp near hnf
N64:                                        ; movmu, stpf, add esp, 4
    mov dword [NEXTA], N65
    mov eax, 0x1A4
    mov edx, F65
    mov ecx, 3
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    pop eax
F65: pop dword [0x7F040]
    add esp, 4
    ret
    jmp near hnf
N65:                                        ; movmp, popf, add esp, 4
    mov dword [NEXTA], N66
    mov eax, 0x1A0
    mov edx, F66
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F66: add [fs:esi + 0x20], ebx
    mov ecx, [esi + 0x24]
    ret
    jmp near hnf
N66:                                        ; movmm, rmgp, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N67
    mov eax, 0x1A8
    mov edx, F67
    mov ecx, 5
    call near pre
    nop
    add esp, [esi + 0x17C]
F67: mov ebx, [0x7F040]
    inc ecx
    nop
    jmp near hnf
N67:                                        ; addm, pf, inc ecx
    mov dword [NEXTA], N68
    mov eax, 0x1A0
    mov edx, F68
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F68: fld dword [0x7F040]
    nop
    add esp, 4
    jmp near hnf
N68:                                        ; movmm, fpf, nop
    mov dword [NEXTA], N69
    mov eax, 0x19C
    mov edx, F69
    mov ecx, 1
    call near pre
    nop
    mov esp, [esi + 0x178]
    push eax
F69: add [0x7F040], ebx
    cmp ecx, ebx
    ret
    jmp near hnf
N69:                                        ; movmu, rmpf, cmp ecx, ebx
    mov dword [NEXTA], N70
    mov eax, 0x1A0
    mov edx, F70
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F70: push dword [0x7F040]
    cmp ecx, ebx
    add esp, 4
    jmp near hnf
N70:                                        ; movmm, pupf, cmp ecx, ebx
    mov dword [NEXTA], N71
    mov eax, 0x19C
    mov edx, F71
    mov ecx, 5
    call near pre
    mov esp, [esi + 0x178]
    push eax
    nop
F71: mov ebx, [0x7F040]
    mov ecx, [esi + 0x90]
    push ecx
    jmp near hnf
N71:                                        ; movmu, pf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N72
    mov eax, 0x1AC
    mov edx, F72
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0x30]
    sub esp, [esi + 0x174]
    nop
    nop
F72: mov bx, [fs:esi + 0x20]
    jmp short N72
    add esp, 4
    jmp near hnf
N72:                                        ; subm, gp16, jmp short N@
    mov dword [NEXTA], N73
    mov eax, 0x1AC
    mov edx, F73
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    sub esp, [esi + 0x174]
    nop
    nop
F73: fld qword [0x7F040]
    pop ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N73:                                        ; subm, fqpf, pop ecx
    mov dword [NEXTA], N74
    mov eax, 0x1AC
    mov edx, F74
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0xD0]
    sub esp, [esi + 0x174]
F74: xchg ebx, [0x7F040]
    mov [esi + 0x28], ecx
    fchs
    jmp near hnf
N74:                                        ; subm, xpf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N75
    mov eax, 0x1A0
    mov edx, F75
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
F75: add [0x7F040], ebx
    mov ecx, [esi + 0x90]
    mov ecx, [esi + 0x90]
    jmp near hnf
N75:                                        ; movm, rmpf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N76
    mov eax, 0x1A0
    mov edx, F76
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
F76: imul ebx, [fs:esi + 0x20]
    mov esp, [esi + 0x17C]
    cmp ecx, ebx
    jmp near hnf
N76:                                        ; movm, imgp, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N77
    mov eax, 0x19C
    mov edx, F77
    mov ecx, 4
    call near pre
    mov esp, [esi + 0x178]
    push eax
F77: movzx ebx, byte [0x7F041]
    mov [esi + 0x28], ecx
    mov esp, [esi + 0x17C]
    jmp near hnf
N77:                                        ; movmu, pfz, mov [esi + 0x28], ecx
    mov dword [NEXTA], N78
    mov eax, 0x1A8
    mov edx, F78
    mov ecx, 3
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    add esp, [esi + 0x17C]
F78: push dword [fs:esi + 0x20]
    inc ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N78:                                        ; addm, pugp, inc ecx
    mov dword [NEXTA], N79
    mov eax, 0x1A8
    mov edx, F79
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    add esp, [esi + 0x17C]
    nop
    nop
F79: cmp ebx, [fs:esi + 0x24]
    jmp short N79
    mov esp, [esi + 0x17C]
    jmp near hnf
N79:                                        ; addm, gpa, jmp short N@
    mov dword [NEXTA], N80
    mov eax, 0x1A8
    mov edx, F80
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    add esp, [esi + 0x17C]
F80: mov bx, [fs:esi + 0x20]
    mov esp, [esi + 0x17C]
    nop
    jmp near hnf
N80:                                        ; addm, gp16, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N81
    mov eax, 0x19C
    mov edx, F81
    mov ecx, 5
    call near pre
    nop
    mov esp, [esi + 0x178]
    push eax
    nop
    nop
F81: add [fs:esi + 0x20], ebx
    pop ecx
    fchs
    jmp near hnf
N81:                                        ; movmu, rmgp, pop ecx
    mov dword [NEXTA], N82
    mov eax, 0x1A0
    mov edx, F82
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F82: add [0x7F040], ebx
    pop ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N82:                                        ; movmm, rmpf, pop ecx
    mov dword [NEXTA], N83
    mov eax, 0x1A0
    mov edx, F83
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F83: jmp dword [0x7F040]
    cmp ecx, ebx
    mov [esi + 0x28], ecx
    jmp near hnf
N83:                                        ; movm, jpf, cmp ecx, ebx
    mov dword [NEXTA], N84
    mov eax, 0x1A0
    mov edx, F84
    mov ecx, 6
    call near pre
    nop
    mov sp, [esi + 0x178]
    nop
F84: fadd dword [fs:esi + 0x20]
    mov [esi + 0x28], ecx
    add esp, 4
    jmp near hnf
N84:                                        ; mov16, fgp, mov [esi + 0x28], ecx
    mov dword [NEXTA], N85
    mov eax, 0x1AC
    mov edx, F85
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    sub esp, [esi + 0x174]
F85: mov bx, [fs:esi + 0x20]
    fchs
    add esp, 4
    jmp near hnf
N85:                                        ; subm, gp16, fchs
    mov dword [NEXTA], N86
    mov eax, 0x1AC
    mov edx, F86
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    sub esp, [esi + 0x174]
    nop
F86: push dword [fs:esi + 0x20]
    nop
    cmp ecx, ebx
    jmp near hnf
N86:                                        ; subm, pugp, nop
    mov dword [NEXTA], N87
    mov eax, 0x1A4
    mov edx, F87
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    pop eax
F87: xchg ebx, [0x7F040]
    inc ecx
    mov esp, [esi + 0x17C]
    jmp near hnf
N87:                                        ; movmp, xpf, inc ecx
    mov dword [NEXTA], N88
    mov eax, 0x1AC
    mov edx, F88
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    sub esp, [esi + 0x174]
    nop
    nop
F88: push dword [0x7F040]
    pop ecx
    mov esp, [esi + 0x17C]
    jmp near hnf
N88:                                        ; subm, pupf, pop ecx
    mov dword [NEXTA], N89
    mov eax, 0x1A0
    mov edx, F89
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
F89: mov bx, [fs:esi + 0x20]
    fchs
    push ecx
    jmp near hnf
N89:                                        ; movm, gp16, fchs
    mov dword [NEXTA], N90
    mov eax, 0x1A0
    mov edx, F90
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
    nop
F90: add [0x7F040], ebx
    fchs
    add esp, 4
    jmp near hnf
N90:                                        ; mov16, rmpf, fchs
    mov dword [NEXTA], N91
    mov eax, 0x1A0
    mov edx, F91
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov sp, [esi + 0x178]
    nop
    nop
F91: movzx ebx, byte [0x7F041]
    fchs
    pop ecx
    jmp near hnf
N91:                                        ; mov16, pfz, fchs
    mov dword [NEXTA], N92
    mov eax, 0x1A4
    mov edx, F92
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F92: fld dword [0x7F040]
    nop
    cmp ecx, ebx
    jmp near hnf
N92:                                        ; movmp, fpf, nop
    mov dword [NEXTA], N93
    mov eax, 0x1AC
    mov edx, F93
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    sub esp, [esi + 0x174]
F93: jmp dword [0x7F040]
    jmp short N93
    pop ecx
    jmp near hnf
N93:                                        ; subm, jpf, jmp short N@
    mov dword [NEXTA], N94
    mov eax, 0x1A8
    mov edx, F94
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    add esp, [esi + 0x17C]
    nop
    nop
F94: xchg ebx, [0x7F040]
    add esp, 4
    fchs
    jmp near hnf
N94:                                        ; addm, xpf, add esp, 4
    mov dword [NEXTA], N95
    mov eax, 0x19C
    mov edx, F95
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    push eax
    nop
    nop
F95: fadd dword [fs:esi + 0x20]
    ret
    mov esp, [esi + 0x17C]
    jmp near hnf
N95:                                        ; movmu, fgp, ret
    BEGIN
    mov dword [NEXTA], N96
    mov eax, 0x1A0
    mov edx, F96
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
F96: mov bx, [fs:esi + 0x20]
    add esp, 4
    mov ecx, [esi + 0x24]
    jmp near hnf
N96:                                        ; movm, gp16, add esp, 4
    mov dword [NEXTA], N97
    mov eax, 0x1A0
    mov edx, F97
    mov ecx, 3
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
F97: jmp dword [0x7F040]
    mov ecx, [esi + 0x90]
    jmp short N97
    jmp near hnf
N97:                                        ; movm, jpf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N98
    mov eax, 0x1A4
    mov edx, F98
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    pop eax
F98: fadd dword [fs:esi + 0x20]
    cmp ecx, ebx
    fchs
    jmp near hnf
N98:                                        ; movmp, fgp, cmp ecx, ebx
    mov dword [NEXTA], N99
    mov eax, 0x1A0
    mov edx, F99
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    nop
    nop
F99: fadd dword [fs:esi + 0x20]
    mov [esi + 0x28], ecx
    jmp short N99
    jmp near hnf
N99:                                        ; movm, fgp, mov [esi + 0x28], ecx
    mov dword [NEXTA], N100
    mov eax, 0x1A4
    mov edx, F100
    mov ecx, 7
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    pop eax
    nop
F100: pop dword [0x7F040]
    mov ecx, [esi + 0x24]
    mov esp, [esi + 0x17C]
    jmp near hnf
N100:                                        ; movmp, popf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N101
    mov eax, 0x1A0
    mov edx, F101
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
F101: imul ebx, [fs:esi + 0x20]
    nop
    ret
    jmp near hnf
N101:                                        ; movm, imgp, nop
    mov dword [NEXTA], N102
    mov eax, 0x1A0
    mov edx, F102
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F102: cmp ebx, [fs:esi + 0x24]
    nop
    mov [esi + 0x28], ecx
    jmp near hnf
N102:                                        ; movmm, gpa, nop
    mov dword [NEXTA], N103
    mov eax, 0x1AC
    mov edx, F103
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    sub esp, [esi + 0x174]
F103: mov bx, [fs:esi + 0x20]
    pop ecx
    cmp ecx, ebx
    jmp near hnf
N103:                                        ; subm, gp16, pop ecx
    mov dword [NEXTA], N104
    mov eax, 0x1A8
    mov edx, F104
    mov ecx, 2
    call near pre
    add esp, [esi + 0x17C]
F104: jmp dword [0x7F040]
    inc ecx
    pop ecx
    jmp near hnf
N104:                                        ; addm, jpf, inc ecx
    mov dword [NEXTA], N105
    mov eax, 0x1A0
    mov edx, F105
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F105: imul ebx, [0x7F040]
    nop
    jmp short N105
    jmp near hnf
N105:                                        ; movmm, imf, nop
    mov dword [NEXTA], N106
    mov eax, 0x1A4
    mov edx, F106
    mov ecx, 5
    call near pre
    mov esp, [esi + 0x178]
    pop eax
F106: xchg ebx, [0x7F040]
    push ecx
    mov ecx, [esi + 0x24]
    jmp near hnf
N106:                                        ; movmp, xpf, push ecx
    mov dword [NEXTA], N107
    mov eax, 0x1A8
    mov edx, F107
    mov ecx, 5
    call near pre
    add esp, [esi + 0x17C]
F107: fld qword [0x7F040]
    mov ecx, [esi + 0x24]
    ret
    jmp near hnf
N107:                                        ; addm, fqpf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N108
    mov eax, 0x1A0
    mov edx, F108
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F108: add [fs:esi + 0x20], ebx
    mov [esi + 0x28], ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N108:                                        ; movmm, rmgp, mov [esi + 0x28], ecx
    mov dword [NEXTA], N109
    mov eax, 0x1A0
    mov edx, F109
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F109: push dword [0x7F040]
    mov [esi + 0x28], ecx
    ret
    jmp near hnf
N109:                                        ; movmm, pupf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N110
    mov eax, 0x1A0
    mov edx, F110
    mov ecx, 5
    call near pre
    nop
    mov esp, [esi + 0x178]
F110: mov ebx, [0x7EFFE]
    cmp ecx, ebx
    add esp, 4
    jmp near hnf
N110:                                        ; movm, pfx, cmp ecx, ebx
    mov dword [NEXTA], N111
    mov eax, 0x1AC
    mov edx, F111
    mov ecx, 5
    call near pre
    nop
    sub esp, [esi + 0x174]
    nop
    nop
F111: mov [fs:esi + 0x20], ebx
    ret
    mov [esi + 0x28], ecx
    jmp near hnf
N111:                                        ; subm, stgp, ret
    mov dword [NEXTA], N112
    mov eax, 0x1A4
    mov edx, F112
    mov ecx, 3
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F112: mov ebx, [0x7EFFE]
    inc ecx
    ret
    jmp near hnf
N112:                                        ; movmp, pfx, inc ecx
    mov dword [NEXTA], N113
    mov eax, 0x1A0
    mov edx, F113
    mov ecx, 5
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F113: fld dword [0x7F040]
    cmp ecx, ebx
    cmp ecx, ebx
    jmp near hnf
N113:                                        ; movmm, fpf, cmp ecx, ebx
    mov dword [NEXTA], N114
    mov eax, 0x1A0
    mov edx, F114
    mov ecx, 5
    call near pre
    nop
    mov esp, [esi + 0x178]
    nop
F114: mov ebx, [fs:esi + 0x20]
    add esp, 4
    mov ecx, [esi + 0x24]
    jmp near hnf
N114:                                        ; movm, gp, add esp, 4
    mov dword [NEXTA], N115
    mov eax, 0x1A0
    mov edx, F115
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov sp, [esi + 0x178]
F115: cmp ebx, [fs:esi + 0x24]
    pop ecx
    cmp ecx, ebx
    jmp near hnf
N115:                                        ; mov16, gpa, pop ecx
    mov dword [NEXTA], N116
    mov eax, 0x1A4
    mov edx, F116
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F116: fadd dword [fs:esi + 0x20]
    ret
    pop ecx
    jmp near hnf
N116:                                        ; movmp, fgp, ret
    mov dword [NEXTA], N117
    mov eax, 0x1A8
    mov edx, F117
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    add esp, [esi + 0x17C]
F117: push dword [fs:esi + 0x20]
    fchs
    cmp ecx, ebx
    jmp near hnf
N117:                                        ; addm, pugp, fchs
    mov dword [NEXTA], N118
    mov eax, 0x1A0
    mov edx, F118
    mov ecx, 4
    call near pre
    mov esp, [esi + 0x178]
F118: mov ebx, [0x7F040]
    mov ecx, [esi + 0x90]
    inc ecx
    jmp near hnf
N118:                                        ; movm, pf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N119
    mov eax, 0x19C
    mov edx, F119
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    push eax
    nop
F119: cmp ebx, [fs:esi + 0x24]
    pop ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N119:                                        ; movmu, gpa, pop ecx
    mov dword [NEXTA], N120
    mov eax, 0x1A0
    mov edx, F120
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
F120: mov [fs:esi + 0x20], ebx
    nop
    jmp short N120
    jmp near hnf
N120:                                        ; movm, stgp, nop
    mov dword [NEXTA], N121
    mov eax, 0x1A0
    mov edx, F121
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
F121: jmp dword [0x7F040]
    pop ecx
    push ecx
    jmp near hnf
N121:                                        ; movm, jpf, pop ecx
    mov dword [NEXTA], N122
    mov eax, 0x19C
    mov edx, F122
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    push eax
F122: fld dword [0x7F040]
    mov esp, [esi + 0x17C]
    mov esp, [esi + 0x17C]
    jmp near hnf
N122:                                        ; movmu, fpf, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N123
    mov eax, 0x1A0
    mov edx, F123
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F123: push dword [fs:esi + 0x20]
    ret
    mov esp, [esi + 0x17C]
    jmp near hnf
N123:                                        ; movmm, pugp, ret
    mov dword [NEXTA], N124
    mov eax, 0x1A4
    mov edx, F124
    mov ecx, 7
    call near pre
    mov esp, [esi + 0x178]
    pop eax
    nop
F124: movzx ebx, byte [0x7F041]
    nop
    pop ecx
    jmp near hnf
N124:                                        ; movmp, pfz, nop
    mov dword [NEXTA], N125
    mov eax, 0x1A0
    mov edx, F125
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
    nop
F125: add ebx, [0x7F040]
    ret
    mov ecx, [esi + 0x24]
    jmp near hnf
N125:                                        ; movmm, pfa, ret
    mov dword [NEXTA], N126
    mov eax, 0x1AC
    mov edx, F126
    mov ecx, 1
    call near pre
    sub esp, [esi + 0x174]
    nop
F126: fld dword [0x7F040]
    fchs
    mov ecx, [esi + 0x90]
    jmp near hnf
N126:                                        ; subm, fpf, fchs
    mov dword [NEXTA], N127
    mov eax, 0x1A8
    mov edx, F127
    mov ecx, 4
    call near pre
    add esp, [esi + 0x17C]
    nop
    nop
F127: mov ebx, [0x7F040]
    pop ecx
    add esp, 4
    jmp near hnf
N127:                                        ; addm, pf, pop ecx
    BEGIN
    mov dword [NEXTA], N128
    mov eax, 0x1A0
    mov edx, F128
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F128: xchg ebx, [0x7F040]
    fchs
    jmp short N128
    jmp near hnf
N128:                                        ; movm, xpf, fchs
    mov dword [NEXTA], N129
    mov eax, 0x1AC
    mov edx, F129
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    sub esp, [esi + 0x174]
F129: xchg ebx, [0x7F040]
    mov [esi + 0x28], ecx
    pop ecx
    jmp near hnf
N129:                                        ; subm, xpf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N130
    mov eax, 0x1A0
    mov edx, F130
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov sp, [esi + 0x178]
    nop
    nop
F130: push dword [0x7F040]
    mov ecx, [esi + 0x24]
    nop
    jmp near hnf
N130:                                        ; mov16, pupf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N131
    mov eax, 0x1A0
    mov edx, F131
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    nop
    nop
F131: add ebx, [0x7F040]
    ret
    mov [esi + 0x28], ecx
    jmp near hnf
N131:                                        ; movm, pfa, ret
    mov dword [NEXTA], N132
    mov eax, 0x1A0
    mov edx, F132
    mov ecx, 3
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
F132: movzx ebx, byte [0x7F041]
    nop
    mov ecx, [esi + 0x24]
    jmp near hnf
N132:                                        ; movm, pfz, nop
    mov dword [NEXTA], N133
    mov eax, 0x1A0
    mov edx, F133
    mov ecx, 3
    call near pre
    nop
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F133: mov ebx, [fs:esi + 0x20]
    mov esp, [esi + 0x17C]
    add esp, 4
    jmp near hnf
N133:                                        ; movmm, gp, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N134
    mov eax, 0x1A0
    mov edx, F134
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov sp, [esi + 0x178]
F134: mov [0x7F040], ebx
    mov [esi + 0x28], ecx
    push ecx
    jmp near hnf
N134:                                        ; mov16, stpf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N135
    mov eax, 0x1A0
    mov edx, F135
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    mov sp, [esi + 0x178]
F135: movzx ebx, byte [0x7F041]
    add esp, 4
    pop ecx
    jmp near hnf
N135:                                        ; mov16, pfz, add esp, 4
    mov dword [NEXTA], N136
    mov eax, 0x19C
    mov edx, F136
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    push eax
    nop
    nop
F136: mov ebx, [0x7EFFE]
    ret
    mov ecx, [esi + 0x90]
    jmp near hnf
N136:                                        ; movmu, pfx, ret
    mov dword [NEXTA], N137
    mov eax, 0x19C
    mov edx, F137
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    push eax
F137: fld dword [0x7F040]
    pop ecx
    pop ecx
    jmp near hnf
N137:                                        ; movmu, fpf, pop ecx
    mov dword [NEXTA], N138
    mov eax, 0x1AC
    mov edx, F138
    mov ecx, 2
    call near pre
    push ecx
    pop ecx
    sub esp, [esi + 0x174]
    nop
F138: cmp ebx, [fs:esi + 0x24]
    add esp, 4
    mov [esi + 0x28], ecx
    jmp near hnf
N138:                                        ; subm, gpa, add esp, 4
    mov dword [NEXTA], N139
    mov eax, 0x1A0
    mov edx, F139
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    nop
F139: mov [fs:esi + 0x20], ebx
    jmp short N139
    push ecx
    jmp near hnf
N139:                                        ; movm, stgp, jmp short N@
    mov dword [NEXTA], N140
    mov eax, 0x1A0
    mov edx, F140
    mov ecx, 0
    call near pre
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F140: imul ebx, [fs:esi + 0x20]
    add esp, 4
    mov [esi + 0x28], ecx
    jmp near hnf
N140:                                        ; movmm, imgp, add esp, 4
    mov dword [NEXTA], N141
    mov eax, 0x1AC
    mov edx, F141
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    sub esp, [esi + 0x174]
F141: add [fs:esi + 0x20], ebx
    nop
    cmp ecx, ebx
    jmp near hnf
N141:                                        ; subm, rmgp, nop
    mov dword [NEXTA], N142
    mov eax, 0x1A0
    mov edx, F142
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov sp, [esi + 0x178]
F142: fld qword [0x7F040]
    cmp ecx, ebx
    add esp, 4
    jmp near hnf
N142:                                        ; mov16, fqpf, cmp ecx, ebx
    mov dword [NEXTA], N143
    mov eax, 0x1AC
    mov edx, F143
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0x30]
    sub esp, [esi + 0x174]
F143: mov ebx, [0x7EFFE]
    mov ecx, [esi + 0x90]
    mov [esi + 0x28], ecx
    jmp near hnf
N143:                                        ; subm, pfx, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N144
    mov eax, 0x19C
    mov edx, F144
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    push eax
    nop
F144: add ebx, [0x7F040]
    mov [esi + 0x28], ecx
    jmp short N144
    jmp near hnf
N144:                                        ; movmu, pfa, mov [esi + 0x28], ecx
    mov dword [NEXTA], N145
    mov eax, 0x1A0
    mov edx, F145
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
F145: add ebx, [0x7F040]
    fchs
    pop ecx
    jmp near hnf
N145:                                        ; movm, pfa, fchs
    mov dword [NEXTA], N146
    mov eax, 0x1A8
    mov edx, F146
    mov ecx, 5
    call near pre
    push ecx
    pop ecx
    add esp, [esi + 0x17C]
F146: push dword [0x7F040]
    pop ecx
    add esp, 4
    jmp near hnf
N146:                                        ; addm, pupf, pop ecx
    mov dword [NEXTA], N147
    mov eax, 0x1A0
    mov edx, F147
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov sp, [esi + 0x178]
F147: mov ebx, [0x7F040]
    ret
    mov [esi + 0x28], ecx
    jmp near hnf
N147:                                        ; mov16, pf, ret
    mov dword [NEXTA], N148
    mov eax, 0x1AC
    mov edx, F148
    mov ecx, 2
    call near pre
    push ecx
    pop ecx
    sub esp, [esi + 0x174]
F148: mov bx, [fs:esi + 0x20]
    cmp ecx, ebx
    nop
    jmp near hnf
N148:                                        ; subm, gp16, cmp ecx, ebx
    mov dword [NEXTA], N149
    mov eax, 0x1A4
    mov edx, F149
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    pop eax
F149: add [fs:esi + 0x20], ebx
    add esp, 4
    pop ecx
    jmp near hnf
N149:                                        ; movmp, rmgp, add esp, 4
    mov dword [NEXTA], N150
    mov eax, 0x1A0
    mov edx, F150
    mov ecx, 3
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F150: mov ebx, [0x7EFFE]
    fchs
    mov ecx, [esi + 0x90]
    jmp near hnf
N150:                                        ; movmm, pfx, fchs
    mov dword [NEXTA], N151
    mov eax, 0x1AC
    mov edx, F151
    mov ecx, 3
    call near pre
    mov [esi + 0x44], ecx
    sub esp, [esi + 0x174]
F151: jmp dword [0x7F040]
    mov ecx, [esi + 0x24]
    pop ecx
    jmp near hnf
N151:                                        ; subm, jpf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N152
    mov eax, 0x1A0
    mov edx, F152
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
    nop
F152: cmp ebx, [fs:esi + 0x24]
    ret
    mov ecx, [esi + 0x90]
    jmp near hnf
N152:                                        ; mov16, gpa, ret
    mov dword [NEXTA], N153
    mov eax, 0x1A0
    mov edx, F153
    mov ecx, 6
    call near pre
    nop
    mov sp, [esi + 0x178]
F153: xchg ebx, [0x7F040]
    push ecx
    inc ecx
    jmp near hnf
N153:                                        ; mov16, xpf, push ecx
    mov dword [NEXTA], N154
    mov eax, 0x1A0
    mov edx, F154
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F154: add [fs:esi + 0x20], ebx
    inc ecx
    nop
    jmp near hnf
N154:                                        ; movmm, rmgp, inc ecx
    mov dword [NEXTA], N155
    mov eax, 0x1A0
    mov edx, F155
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov sp, [esi + 0x178]
F155: add [0x7F040], ebx
    jmp short N155
    ret
    jmp near hnf
N155:                                        ; mov16, rmpf, jmp short N@
    mov dword [NEXTA], N156
    mov eax, 0x1A8
    mov edx, F156
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0xD0]
    add esp, [esi + 0x17C]
    nop
    nop
F156: add [fs:esi + 0x20], ebx
    fchs
    pop ecx
    jmp near hnf
N156:                                        ; addm, rmgp, fchs
    mov dword [NEXTA], N157
    mov eax, 0x1A0
    mov edx, F157
    mov ecx, 5
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
F157: push dword [fs:esi + 0x20]
    nop
    push ecx
    jmp near hnf
N157:                                        ; movm, pugp, nop
    mov dword [NEXTA], N158
    mov eax, 0x1A4
    mov edx, F158
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    pop eax
F158: imul ebx, [0x7F040]
    mov ecx, [esi + 0x90]
    inc ecx
    jmp near hnf
N158:                                        ; movmp, imf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N159
    mov eax, 0x19C
    mov edx, F159
    mov ecx, 2
    call near pre
    nop
    mov esp, [esi + 0x178]
    push eax
F159: mov ebx, [0x7EFFE]
    push ecx
    cmp ecx, ebx
    jmp near hnf
N159:                                        ; movmu, pfx, push ecx
    BEGIN
    mov dword [NEXTA], N160
    mov eax, 0x1A0
    mov edx, F160
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
F160: imul ebx, [fs:esi + 0x20]
    nop
    mov esp, [esi + 0x17C]
    jmp near hnf
N160:                                        ; movm, imgp, nop
    mov dword [NEXTA], N161
    mov eax, 0x1A8
    mov edx, F161
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    add esp, [esi + 0x17C]
    nop
    nop
F161: pop dword [0x7F040]
    jmp short N161
    mov esp, [esi + 0x17C]
    jmp near hnf
N161:                                        ; addm, popf, jmp short N@
    mov dword [NEXTA], N162
    mov eax, 0x1A4
    mov edx, F162
    mov ecx, 4
    call near pre
    nop
    mov esp, [esi + 0x178]
    pop eax
F162: imul ebx, [fs:esi + 0x20]
    inc ecx
    fchs
    jmp near hnf
N162:                                        ; movmp, imgp, inc ecx
    mov dword [NEXTA], N163
    mov eax, 0x1A0
    mov edx, F163
    mov ecx, 7
    call near pre
    mov sp, [esi + 0x178]
    nop
    nop
F163: cmp ebx, [fs:esi + 0x24]
    inc ecx
    nop
    jmp near hnf
N163:                                        ; mov16, gpa, inc ecx
    mov dword [NEXTA], N164
    mov eax, 0x1AC
    mov edx, F164
    mov ecx, 7
    call near pre
    sub esp, [esi + 0x174]
F164: push dword [fs:esi + 0x20]
    fchs
    mov esp, [esi + 0x17C]
    jmp near hnf
N164:                                        ; subm, pugp, fchs
    mov dword [NEXTA], N165
    mov eax, 0x1A4
    mov edx, F165
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F165: cmp ebx, [fs:esi + 0x24]
    pop ecx
    mov ecx, [esi + 0x24]
    jmp near hnf
N165:                                        ; movmp, gpa, pop ecx
    mov dword [NEXTA], N166
    mov eax, 0x1AC
    mov edx, F166
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    sub esp, [esi + 0x174]
    nop
    nop
F166: add [0x7F040], ebx
    mov [esi + 0x28], ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N166:                                        ; subm, rmpf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N167
    mov eax, 0x19C
    mov edx, F167
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    push eax
F167: mov ebx, [fs:esi + 0x20]
    mov esp, [esi + 0x17C]
    nop
    jmp near hnf
N167:                                        ; movmu, gp, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N168
    mov eax, 0x1A4
    mov edx, F168
    mov ecx, 1
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F168: add ebx, [0x7F040]
    add esp, 4
    pop ecx
    jmp near hnf
N168:                                        ; movmp, pfa, add esp, 4
    mov dword [NEXTA], N169
    mov eax, 0x1A8
    mov edx, F169
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    add esp, [esi + 0x17C]
F169: imul ebx, [fs:esi + 0x20]
    nop
    jmp short N169
    jmp near hnf
N169:                                        ; addm, imgp, nop
    mov dword [NEXTA], N170
    mov eax, 0x1A8
    mov edx, F170
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    add esp, [esi + 0x17C]
F170: imul ebx, [0x7F040]
    nop
    push ecx
    jmp near hnf
N170:                                        ; addm, imf, nop
    mov dword [NEXTA], N171
    mov eax, 0x1A8
    mov edx, F171
    mov ecx, 3
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    add esp, [esi + 0x17C]
    nop
    nop
F171: push dword [fs:esi + 0x20]
    jmp short N171
    mov [esi + 0x28], ecx
    jmp near hnf
N171:                                        ; addm, pugp, jmp short N@
    mov dword [NEXTA], N172
    mov eax, 0x1A4
    mov edx, F172
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F172: push dword [fs:esi + 0x20]
    cmp ecx, ebx
    push ecx
    jmp near hnf
N172:                                        ; movmp, pugp, cmp ecx, ebx
    mov dword [NEXTA], N173
    mov eax, 0x1A8
    mov edx, F173
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
F173: fld qword [0x7F040]
    ret
    ret
    jmp near hnf
N173:                                        ; addm, fqpf, ret
    mov dword [NEXTA], N174
    mov eax, 0x1A0
    mov edx, F174
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0xD0]
    mov sp, [esi + 0x178]
    nop
    nop
F174: add [fs:esi + 0x20], ebx
    cmp ecx, ebx
    jmp short N174
    jmp near hnf
N174:                                        ; mov16, rmgp, cmp ecx, ebx
    mov dword [NEXTA], N175
    mov eax, 0x1A0
    mov edx, F175
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov sp, [esi + 0x178]
F175: jmp dword [0x7F040]
    cmp ecx, ebx
    nop
    jmp near hnf
N175:                                        ; mov16, jpf, cmp ecx, ebx
    mov dword [NEXTA], N176
    mov eax, 0x1A8
    mov edx, F176
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
F176: mov ebx, [0x7EFFE]
    inc ecx
    jmp short N176
    jmp near hnf
N176:                                        ; addm, pfx, inc ecx
    mov dword [NEXTA], N177
    mov eax, 0x1A0
    mov edx, F177
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F177: fld qword [0x7F040]
    nop
    jmp short N177
    jmp near hnf
N177:                                        ; movmm, fqpf, nop
    mov dword [NEXTA], N178
    mov eax, 0x1AC
    mov edx, F178
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    sub esp, [esi + 0x174]
    nop
F178: fld qword [0x7F040]
    fchs
    mov [esi + 0x28], ecx
    jmp near hnf
N178:                                        ; subm, fqpf, fchs
    mov dword [NEXTA], N179
    mov eax, 0x1A0
    mov edx, F179
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F179: pop dword [0x7F040]
    mov ecx, [esi + 0x90]
    inc ecx
    jmp near hnf
N179:                                        ; movmm, popf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N180
    mov eax, 0x1A0
    mov edx, F180
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F180: movzx ebx, byte [0x7F041]
    nop
    mov [esi + 0x28], ecx
    jmp near hnf
N180:                                        ; movm, pfz, nop
    mov dword [NEXTA], N181
    mov eax, 0x1A0
    mov edx, F181
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F181: cmp ebx, [fs:esi + 0x24]
    add esp, 4
    mov esp, [esi + 0x17C]
    jmp near hnf
N181:                                        ; movm, gpa, add esp, 4
    mov dword [NEXTA], N182
    mov eax, 0x1A0
    mov edx, F182
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
F182: fadd dword [fs:esi + 0x20]
    pop ecx
    fchs
    jmp near hnf
N182:                                        ; movm, fgp, pop ecx
    mov dword [NEXTA], N183
    mov eax, 0x1A0
    mov edx, F183
    mov ecx, 5
    call near pre
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F183: jmp dword [0x7F040]
    inc ecx
    nop
    jmp near hnf
N183:                                        ; movmm, jpf, inc ecx
    mov dword [NEXTA], N184
    mov eax, 0x1A4
    mov edx, F184
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    pop eax
F184: add ebx, [0x7F040]
    jmp short N184
    add esp, 4
    jmp near hnf
N184:                                        ; movmp, pfa, jmp short N@
    mov dword [NEXTA], N185
    mov eax, 0x1AC
    mov edx, F185
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    sub esp, [esi + 0x174]
    nop
    nop
F185: mov [fs:esi + 0x20], ebx
    mov esp, [esi + 0x17C]
    nop
    jmp near hnf
N185:                                        ; subm, stgp, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N186
    mov eax, 0x1A8
    mov edx, F186
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
    nop
F186: fadd dword [fs:esi + 0x20]
    push ecx
    pop ecx
    jmp near hnf
N186:                                        ; addm, fgp, push ecx
    mov dword [NEXTA], N187
    mov eax, 0x19C
    mov edx, F187
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    push eax
    nop
F187: jmp dword [0x7F040]
    fchs
    mov [esi + 0x28], ecx
    jmp near hnf
N187:                                        ; movmu, jpf, fchs
    mov dword [NEXTA], N188
    mov eax, 0x19C
    mov edx, F188
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    push eax
F188: mov ebx, [fs:esi + 0x20]
    mov ecx, [esi + 0x24]
    inc ecx
    jmp near hnf
N188:                                        ; movmu, gp, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N189
    mov eax, 0x19C
    mov edx, F189
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    push eax
F189: fld qword [0x7F040]
    mov ecx, [esi + 0x90]
    mov [esi + 0x28], ecx
    jmp near hnf
N189:                                        ; movmu, fqpf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N190
    mov eax, 0x1AC
    mov edx, F190
    mov ecx, 6
    call near pre
    nop
    sub esp, [esi + 0x174]
F190: add [0x7F040], ebx
    fchs
    mov esp, [esi + 0x17C]
    jmp near hnf
N190:                                        ; subm, rmpf, fchs
    mov dword [NEXTA], N191
    mov eax, 0x1A0
    mov edx, F191
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    mov sp, [esi + 0x178]
F191: push dword [fs:esi + 0x20]
    add esp, 4
    fchs
    jmp near hnf
N191:                                        ; mov16, pugp, add esp, 4
    BEGIN
    mov dword [NEXTA], N192
    mov eax, 0x1A8
    mov edx, F192
    mov ecx, 4
    call near pre
    push ecx
    pop ecx
    add esp, [esi + 0x17C]
    nop
    nop
F192: imul ebx, [0x7F040]
    fchs
    nop
    jmp near hnf
N192:                                        ; addm, imf, fchs
    mov dword [NEXTA], N193
    mov eax, 0x1A0
    mov edx, F193
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    nop
    nop
F193: imul ebx, [fs:esi + 0x20]
    mov ecx, [esi + 0x24]
    mov ecx, [esi + 0x24]
    jmp near hnf
N193:                                        ; movm, imgp, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N194
    mov eax, 0x1AC
    mov edx, F194
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0xD0]
    sub esp, [esi + 0x174]
F194: pop dword [0x7F040]
    jmp short N194
    inc ecx
    jmp near hnf
N194:                                        ; subm, popf, jmp short N@
    mov dword [NEXTA], N195
    mov eax, 0x1AC
    mov edx, F195
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    sub esp, [esi + 0x174]
F195: fld qword [0x7F040]
    jmp short N195
    cmp ecx, ebx
    jmp near hnf
N195:                                        ; subm, fqpf, jmp short N@
    mov dword [NEXTA], N196
    mov eax, 0x1A8
    mov edx, F196
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
    nop
    nop
F196: fadd dword [fs:esi + 0x20]
    pop ecx
    mov ecx, [esi + 0x24]
    jmp near hnf
N196:                                        ; addm, fgp, pop ecx
    mov dword [NEXTA], N197
    mov eax, 0x1AC
    mov edx, F197
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    sub esp, [esi + 0x174]
F197: mov ebx, [0x7EFFE]
    pop ecx
    inc ecx
    jmp near hnf
N197:                                        ; subm, pfx, pop ecx
    mov dword [NEXTA], N198
    mov eax, 0x1A0
    mov edx, F198
    mov ecx, 2
    call near pre
    mov sp, [esi + 0x178]
F198: pop dword [0x7F040]
    add esp, 4
    fchs
    jmp near hnf
N198:                                        ; mov16, popf, add esp, 4
    mov dword [NEXTA], N199
    mov eax, 0x1A0
    mov edx, F199
    mov ecx, 7
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
F199: movzx ebx, byte [0x7F041]
    fchs
    pop ecx
    jmp near hnf
N199:                                        ; movm, pfz, fchs
    mov dword [NEXTA], N200
    mov eax, 0x1A4
    mov edx, F200
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    pop eax
    nop
F200: jmp dword [0x7F040]
    mov esp, [esi + 0x17C]
    jmp short N200
    jmp near hnf
N200:                                        ; movmp, jpf, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N201
    mov eax, 0x1A8
    mov edx, F201
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    add esp, [esi + 0x17C]
F201: pop dword [0x7F040]
    pop ecx
    nop
    jmp near hnf
N201:                                        ; addm, popf, pop ecx
    mov dword [NEXTA], N202
    mov eax, 0x1A0
    mov edx, F202
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0x30]
    mov sp, [esi + 0x178]
F202: mov ebx, [fs:esi + 0x20]
    mov ecx, [esi + 0x90]
    jmp short N202
    jmp near hnf
N202:                                        ; mov16, gp, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N203
    mov eax, 0x1A0
    mov edx, F203
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov sp, [esi + 0x178]
F203: jmp dword [0x7F040]
    jmp short N203
    mov ecx, [esi + 0x90]
    jmp near hnf
N203:                                        ; mov16, jpf, jmp short N@
    mov dword [NEXTA], N204
    mov eax, 0x1A0
    mov edx, F204
    mov ecx, 4
    call near pre
    nop
    mov esp, [esi + 0x178]
F204: mov ebx, [0x7F040]
    pop ecx
    mov ecx, [esi + 0x24]
    jmp near hnf
N204:                                        ; movm, pf, pop ecx
    mov dword [NEXTA], N205
    mov eax, 0x1A0
    mov edx, F205
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov sp, [esi + 0x178]
    nop
    nop
F205: mov ebx, [0x7F040]
    mov [esi + 0x28], ecx
    mov esp, [esi + 0x17C]
    jmp near hnf
N205:                                        ; mov16, pf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N206
    mov eax, 0x1A0
    mov edx, F206
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    nop
F206: mov [0x7F040], ebx
    mov ecx, [esi + 0x24]
    inc ecx
    jmp near hnf
N206:                                        ; movm, stpf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N207
    mov eax, 0x1A4
    mov edx, F207
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    pop eax
F207: add [0x7F040], ebx
    mov ecx, [esi + 0x24]
    pop ecx
    jmp near hnf
N207:                                        ; movmp, rmpf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N208
    mov eax, 0x1A0
    mov edx, F208
    mov ecx, 7
    call near pre
    nop
    mov sp, [esi + 0x178]
F208: mov ebx, [0x7F040]
    fchs
    add esp, 4
    jmp near hnf
N208:                                        ; mov16, pf, fchs
    mov dword [NEXTA], N209
    mov eax, 0x1AC
    mov edx, F209
    mov ecx, 1
    call near pre
    sub esp, [esi + 0x174]
F209: mov [0x7F040], ebx
    jmp short N209
    ret
    jmp near hnf
N209:                                        ; subm, stpf, jmp short N@
    mov dword [NEXTA], N210
    mov eax, 0x1A0
    mov edx, F210
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
    nop
    nop
F210: fadd dword [fs:esi + 0x20]
    push ecx
    fchs
    jmp near hnf
N210:                                        ; mov16, fgp, push ecx
    mov dword [NEXTA], N211
    mov eax, 0x1A0
    mov edx, F211
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F211: fld dword [0x7F040]
    mov [esi + 0x28], ecx
    ret
    jmp near hnf
N211:                                        ; movmm, fpf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N212
    mov eax, 0x1A0
    mov edx, F212
    mov ecx, 0
    call near pre
    mov sp, [esi + 0x178]
F212: mov [0x7F040], ebx
    ret
    ret
    jmp near hnf
N212:                                        ; mov16, stpf, ret
    mov dword [NEXTA], N213
    mov eax, 0x1A0
    mov edx, F213
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F213: cmp ebx, [fs:esi + 0x24]
    fchs
    inc ecx
    jmp near hnf
N213:                                        ; movmm, gpa, fchs
    mov dword [NEXTA], N214
    mov eax, 0x1A0
    mov edx, F214
    mov ecx, 5
    call near pre
    nop
    mov sp, [esi + 0x178]
    nop
    nop
F214: fld dword [0x7F040]
    mov ecx, [esi + 0x24]
    inc ecx
    jmp near hnf
N214:                                        ; mov16, fpf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N215
    mov eax, 0x1A8
    mov edx, F215
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    add esp, [esi + 0x17C]
    nop
    nop
F215: add [fs:esi + 0x20], ebx
    mov [esi + 0x28], ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N215:                                        ; addm, rmgp, mov [esi + 0x28], ecx
    mov dword [NEXTA], N216
    mov eax, 0x1A4
    mov edx, F216
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F216: push dword [fs:esi + 0x20]
    inc ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N216:                                        ; movmp, pugp, inc ecx
    mov dword [NEXTA], N217
    mov eax, 0x1A8
    mov edx, F217
    mov ecx, 3
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    add esp, [esi + 0x17C]
    nop
F217: movzx ebx, byte [0x7F041]
    mov ecx, [esi + 0x24]
    mov esp, [esi + 0x17C]
    jmp near hnf
N217:                                        ; addm, pfz, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N218
    mov eax, 0x1A0
    mov edx, F218
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
    nop
F218: xchg ebx, [0x7F040]
    mov ecx, [esi + 0x90]
    mov [esi + 0x28], ecx
    jmp near hnf
N218:                                        ; movmm, xpf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N219
    mov eax, 0x1A0
    mov edx, F219
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    nop
    nop
F219: jmp dword [0x7F040]
    jmp short N219
    cmp ecx, ebx
    jmp near hnf
N219:                                        ; movm, jpf, jmp short N@
    mov dword [NEXTA], N220
    mov eax, 0x1AC
    mov edx, F220
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0xD0]
    sub esp, [esi + 0x174]
F220: xchg ebx, [0x7F040]
    nop
    fchs
    jmp near hnf
N220:                                        ; subm, xpf, nop
    mov dword [NEXTA], N221
    mov eax, 0x1A8
    mov edx, F221
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    add esp, [esi + 0x17C]
F221: mov bx, [fs:esi + 0x20]
    cmp ecx, ebx
    nop
    jmp near hnf
N221:                                        ; addm, gp16, cmp ecx, ebx
    mov dword [NEXTA], N222
    mov eax, 0x19C
    mov edx, F222
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    push eax
F222: mov ebx, [0x7F040]
    nop
    cmp ecx, ebx
    jmp near hnf
N222:                                        ; movmu, pf, nop
    mov dword [NEXTA], N223
    mov eax, 0x1A0
    mov edx, F223
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F223: xchg ebx, [0x7F040]
    fchs
    push ecx
    jmp near hnf
N223:                                        ; movm, xpf, fchs
    BEGIN
    mov dword [NEXTA], N224
    mov eax, 0x1A0
    mov edx, F224
    mov ecx, 5
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
F224: jmp dword [0x7F040]
    mov ecx, [esi + 0x90]
    jmp short N224
    jmp near hnf
N224:                                        ; movm, jpf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N225
    mov eax, 0x1A4
    mov edx, F225
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    pop eax
F225: movzx ebx, byte [0x7F041]
    mov esp, [esi + 0x17C]
    fchs
    jmp near hnf
N225:                                        ; movmp, pfz, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N226
    mov eax, 0x1A0
    mov edx, F226
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F226: mov [fs:esi + 0x20], ebx
    mov ecx, [esi + 0x90]
    pop ecx
    jmp near hnf
N226:                                        ; movmm, stgp, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N227
    mov eax, 0x19C
    mov edx, F227
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    push eax
F227: pop dword [0x7F040]
    mov [esi + 0x28], ecx
    push ecx
    jmp near hnf
N227:                                        ; movmu, popf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N228
    mov eax, 0x1A4
    mov edx, F228
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    pop eax
    nop
F228: mov ebx, [0x7EFFE]
    push ecx
    ret
    jmp near hnf
N228:                                        ; movmp, pfx, push ecx
    mov dword [NEXTA], N229
    mov eax, 0x19C
    mov edx, F229
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    push eax
F229: mov bx, [fs:esi + 0x20]
    cmp ecx, ebx
    mov ecx, [esi + 0x24]
    jmp near hnf
N229:                                        ; movmu, gp16, cmp ecx, ebx
    mov dword [NEXTA], N230
    mov eax, 0x1A0
    mov edx, F230
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F230: push dword [0x7F040]
    mov ecx, [esi + 0x90]
    cmp ecx, ebx
    jmp near hnf
N230:                                        ; movm, pupf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N231
    mov eax, 0x1A4
    mov edx, F231
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    pop eax
    nop
F231: mov ebx, [0x7EFFE]
    mov ecx, [esi + 0x90]
    mov ecx, [esi + 0x90]
    jmp near hnf
N231:                                        ; movmp, pfx, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N232
    mov eax, 0x1AC
    mov edx, F232
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0xD0]
    sub esp, [esi + 0x174]
F232: mov [0x7F040], ebx
    mov ecx, [esi + 0x90]
    pop ecx
    jmp near hnf
N232:                                        ; subm, stpf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N233
    mov eax, 0x1AC
    mov edx, F233
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    sub esp, [esi + 0x174]
F233: mov bx, [fs:esi + 0x20]
    nop
    cmp ecx, ebx
    jmp near hnf
N233:                                        ; subm, gp16, nop
    mov dword [NEXTA], N234
    mov eax, 0x1A0
    mov edx, F234
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F234: fld qword [0x7F040]
    push ecx
    mov esp, [esi + 0x17C]
    jmp near hnf
N234:                                        ; movmm, fqpf, push ecx
    mov dword [NEXTA], N235
    mov eax, 0x1AC
    mov edx, F235
    mov ecx, 6
    call near pre
    sub esp, [esi + 0x174]
F235: fadd dword [fs:esi + 0x20]
    fchs
    push ecx
    jmp near hnf
N235:                                        ; subm, fgp, fchs
    mov dword [NEXTA], N236
    mov eax, 0x1A0
    mov edx, F236
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov sp, [esi + 0x178]
F236: cmp ebx, [fs:esi + 0x24]
    mov esp, [esi + 0x17C]
    nop
    jmp near hnf
N236:                                        ; mov16, gpa, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N237
    mov eax, 0x19C
    mov edx, F237
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    push eax
F237: mov ebx, [fs:esi + 0x20]
    mov [esi + 0x28], ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N237:                                        ; movmu, gp, mov [esi + 0x28], ecx
    mov dword [NEXTA], N238
    mov eax, 0x1A0
    mov edx, F238
    mov ecx, 3
    call near pre
    mov sp, [esi + 0x178]
F238: mov ebx, [0x7EFFE]
    cmp ecx, ebx
    cmp ecx, ebx
    jmp near hnf
N238:                                        ; mov16, pfx, cmp ecx, ebx
    mov dword [NEXTA], N239
    mov eax, 0x1AC
    mov edx, F239
    mov ecx, 4
    call near pre
    nop
    sub esp, [esi + 0x174]
    nop
    nop
F239: cmp ebx, [fs:esi + 0x24]
    jmp short N239
    mov ecx, [esi + 0x24]
    jmp near hnf
N239:                                        ; subm, gpa, jmp short N@
    mov dword [NEXTA], N240
    mov eax, 0x1AC
    mov edx, F240
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    sub esp, [esi + 0x174]
F240: fld qword [0x7F040]
    ret
    jmp short N240
    jmp near hnf
N240:                                        ; subm, fqpf, ret
    mov dword [NEXTA], N241
    mov eax, 0x1A0
    mov edx, F241
    mov ecx, 2
    call near pre
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F241: mov ebx, [fs:esi + 0x20]
    mov ecx, [esi + 0x90]
    nop
    jmp near hnf
N241:                                        ; movmm, gp, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N242
    mov eax, 0x1AC
    mov edx, F242
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    sub esp, [esi + 0x174]
    nop
F242: mov ebx, [0x7F040]
    jmp short N242
    fchs
    jmp near hnf
N242:                                        ; subm, pf, jmp short N@
    mov dword [NEXTA], N243
    mov eax, 0x1A0
    mov edx, F243
    mov ecx, 0
    call near pre
    mov sp, [esi + 0x178]
F243: fadd dword [fs:esi + 0x20]
    mov esp, [esi + 0x17C]
    push ecx
    jmp near hnf
N243:                                        ; mov16, fgp, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N244
    mov eax, 0x1A0
    mov edx, F244
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    nop
    nop
F244: add [0x7F040], ebx
    mov [esi + 0x28], ecx
    mov ecx, [esi + 0x24]
    jmp near hnf
N244:                                        ; movm, rmpf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N245
    mov eax, 0x1A8
    mov edx, F245
    mov ecx, 7
    call near pre
    add esp, [esi + 0x17C]
    nop
    nop
F245: push dword [0x7F040]
    mov ecx, [esi + 0x24]
    fchs
    jmp near hnf
N245:                                        ; addm, pupf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N246
    mov eax, 0x1AC
    mov edx, F246
    mov ecx, 7
    call near pre
    push ecx
    pop ecx
    sub esp, [esi + 0x174]
F246: push dword [0x7F040]
    fchs
    mov [esi + 0x28], ecx
    jmp near hnf
N246:                                        ; subm, pupf, fchs
    mov dword [NEXTA], N247
    mov eax, 0x1A0
    mov edx, F247
    mov ecx, 7
    call near pre
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F247: movzx ebx, byte [0x7F041]
    ret
    fchs
    jmp near hnf
N247:                                        ; movmm, pfz, ret
    mov dword [NEXTA], N248
    mov eax, 0x1AC
    mov edx, F248
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    sub esp, [esi + 0x174]
F248: imul ebx, [0x7F040]
    mov esp, [esi + 0x17C]
    nop
    jmp near hnf
N248:                                        ; subm, imf, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N249
    mov eax, 0x1A8
    mov edx, F249
    mov ecx, 6
    call near pre
    push ecx
    pop ecx
    add esp, [esi + 0x17C]
F249: mov ebx, [fs:esi + 0x20]
    nop
    nop
    jmp near hnf
N249:                                        ; addm, gp, nop
    mov dword [NEXTA], N250
    mov eax, 0x1A0
    mov edx, F250
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov sp, [esi + 0x178]
F250: add ebx, [0x7F040]
    mov esp, [esi + 0x17C]
    inc ecx
    jmp near hnf
N250:                                        ; mov16, pfa, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N251
    mov eax, 0x1A8
    mov edx, F251
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    add esp, [esi + 0x17C]
    nop
    nop
F251: imul ebx, [0x7F040]
    mov [esi + 0x28], ecx
    mov ecx, [esi + 0x24]
    jmp near hnf
N251:                                        ; addm, imf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N252
    mov eax, 0x1A4
    mov edx, F252
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    pop eax
F252: imul ebx, [0x7F040]
    push ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N252:                                        ; movmp, imf, push ecx
    mov dword [NEXTA], N253
    mov eax, 0x1A0
    mov edx, F253
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov sp, [esi + 0x178]
    nop
F253: add ebx, [0x7F040]
    cmp ecx, ebx
    jmp short N253
    jmp near hnf
N253:                                        ; mov16, pfa, cmp ecx, ebx
    mov dword [NEXTA], N254
    mov eax, 0x1A4
    mov edx, F254
    mov ecx, 3
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    pop eax
    nop
F254: mov ebx, [0x7F040]
    ret
    nop
    jmp near hnf
N254:                                        ; movmp, pf, ret
    mov dword [NEXTA], N255
    mov eax, 0x1A0
    mov edx, F255
    mov ecx, 3
    call near pre
    nop
    mov esp, [esi + 0x178]
    nop
    nop
F255: movzx ebx, byte [0x7F041]
    mov [esi + 0x28], ecx
    ret
    jmp near hnf
N255:                                        ; movm, pfz, mov [esi + 0x28], ecx
    BEGIN
    mov dword [NEXTA], N256
    mov eax, 0x1A8
    mov edx, F256
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0xD0]
    add esp, [esi + 0x17C]
F256: imul ebx, [fs:esi + 0x20]
    push ecx
    mov esp, [esi + 0x17C]
    jmp near hnf
N256:                                        ; addm, imgp, push ecx
    mov dword [NEXTA], N257
    mov eax, 0x1A0
    mov edx, F257
    mov ecx, 0
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
    nop
F257: mov ebx, [fs:esi + 0x20]
    mov ecx, [esi + 0x24]
    pop ecx
    jmp near hnf
N257:                                        ; movmm, gp, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N258
    mov eax, 0x1AC
    mov edx, F258
    mov ecx, 4
    call near pre
    push ecx
    pop ecx
    sub esp, [esi + 0x174]
    nop
F258: imul ebx, [fs:esi + 0x20]
    mov ecx, [esi + 0x90]
    mov [esi + 0x28], ecx
    jmp near hnf
N258:                                        ; subm, imgp, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N259
    mov eax, 0x1A0
    mov edx, F259
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov sp, [esi + 0x178]
F259: jmp dword [0x7F040]
    ret
    fchs
    jmp near hnf
N259:                                        ; mov16, jpf, ret
    mov dword [NEXTA], N260
    mov eax, 0x19C
    mov edx, F260
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    push eax
    nop
F260: push dword [0x7F040]
    cmp ecx, ebx
    mov ecx, [esi + 0x24]
    jmp near hnf
N260:                                        ; movmu, pupf, cmp ecx, ebx
    mov dword [NEXTA], N261
    mov eax, 0x1A8
    mov edx, F261
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0x30]
    add esp, [esi + 0x17C]
F261: cmp ebx, [fs:esi + 0x24]
    nop
    fchs
    jmp near hnf
N261:                                        ; addm, gpa, nop
    mov dword [NEXTA], N262
    mov eax, 0x1A0
    mov edx, F262
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
    nop
F262: push dword [0x7F040]
    nop
    ret
    jmp near hnf
N262:                                        ; mov16, pupf, nop
    mov dword [NEXTA], N263
    mov eax, 0x1A0
    mov edx, F263
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F263: xchg ebx, [0x7F040]
    inc ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N263:                                        ; movmm, xpf, inc ecx
    mov dword [NEXTA], N264
    mov eax, 0x1A0
    mov edx, F264
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
F264: mov [fs:esi + 0x20], ebx
    mov ecx, [esi + 0x90]
    inc ecx
    jmp near hnf
N264:                                        ; movm, stgp, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N265
    mov eax, 0x1A4
    mov edx, F265
    mov ecx, 3
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F265: add ebx, [0x7F040]
    cmp ecx, ebx
    mov ecx, [esi + 0x90]
    jmp near hnf
N265:                                        ; movmp, pfa, cmp ecx, ebx
    mov dword [NEXTA], N266
    mov eax, 0x1A0
    mov edx, F266
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
F266: push dword [0x7F040]
    inc ecx
    nop
    jmp near hnf
N266:                                        ; mov16, pupf, inc ecx
    mov dword [NEXTA], N267
    mov eax, 0x1A0
    mov edx, F267
    mov ecx, 3
    call near pre
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F267: xchg ebx, [0x7F040]
    cmp ecx, ebx
    push ecx
    jmp near hnf
N267:                                        ; movmm, xpf, cmp ecx, ebx
    mov dword [NEXTA], N268
    mov eax, 0x1A8
    mov edx, F268
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    add esp, [esi + 0x17C]
    nop
F268: fld qword [0x7F040]
    push ecx
    nop
    jmp near hnf
N268:                                        ; addm, fqpf, push ecx
    mov dword [NEXTA], N269
    mov eax, 0x19C
    mov edx, F269
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    push eax
    nop
    nop
F269: push dword [fs:esi + 0x20]
    push ecx
    mov ecx, [esi + 0x24]
    jmp near hnf
N269:                                        ; movmu, pugp, push ecx
    mov dword [NEXTA], N270
    mov eax, 0x1A0
    mov edx, F270
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F270: add [fs:esi + 0x20], ebx
    mov esp, [esi + 0x17C]
    fchs
    jmp near hnf
N270:                                        ; movmm, rmgp, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N271
    mov eax, 0x1A0
    mov edx, F271
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    nop
F271: mov [0x7F040], ebx
    mov esp, [esi + 0x17C]
    nop
    jmp near hnf
N271:                                        ; movm, stpf, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N272
    mov eax, 0x1A8
    mov edx, F272
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    add esp, [esi + 0x17C]
    nop
F272: add [fs:esi + 0x20], ebx
    mov [esi + 0x28], ecx
    pop ecx
    jmp near hnf
N272:                                        ; addm, rmgp, mov [esi + 0x28], ecx
    mov dword [NEXTA], N273
    mov eax, 0x1A0
    mov edx, F273
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
F273: push dword [0x7F040]
    pop ecx
    add esp, 4
    jmp near hnf
N273:                                        ; movm, pupf, pop ecx
    mov dword [NEXTA], N274
    mov eax, 0x1A0
    mov edx, F274
    mov ecx, 3
    call near pre
    push ecx
    pop ecx
    mov sp, [esi + 0x178]
    nop
F274: fld qword [0x7F040]
    cmp ecx, ebx
    fchs
    jmp near hnf
N274:                                        ; mov16, fqpf, cmp ecx, ebx
    mov dword [NEXTA], N275
    mov eax, 0x19C
    mov edx, F275
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    push eax
    nop
F275: imul ebx, [0x7F040]
    mov ecx, [esi + 0x90]
    mov ecx, [esi + 0x24]
    jmp near hnf
N275:                                        ; movmu, imf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N276
    mov eax, 0x1A0
    mov edx, F276
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    nop
F276: imul ebx, [fs:esi + 0x20]
    mov ecx, [esi + 0x90]
    inc ecx
    jmp near hnf
N276:                                        ; movm, imgp, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N277
    mov eax, 0x1A0
    mov edx, F277
    mov ecx, 6
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F277: mov ebx, [0x7F040]
    add esp, 4
    mov ecx, [esi + 0x90]
    jmp near hnf
N277:                                        ; movmm, pf, add esp, 4
    mov dword [NEXTA], N278
    mov eax, 0x1A4
    mov edx, F278
    mov ecx, 6
    call near pre
    nop
    mov esp, [esi + 0x178]
    pop eax
F278: cmp ebx, [fs:esi + 0x24]
    cmp ecx, ebx
    pop ecx
    jmp near hnf
N278:                                        ; movmp, gpa, cmp ecx, ebx
    mov dword [NEXTA], N279
    mov eax, 0x1A0
    mov edx, F279
    mov ecx, 1
    call near pre
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F279: add [0x7F040], ebx
    fchs
    mov ecx, [esi + 0x90]
    jmp near hnf
N279:                                        ; movmm, rmpf, fchs
    mov dword [NEXTA], N280
    mov eax, 0x1A8
    mov edx, F280
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
F280: jmp dword [0x7F040]
    nop
    ret
    jmp near hnf
N280:                                        ; addm, jpf, nop
    mov dword [NEXTA], N281
    mov eax, 0x1A0
    mov edx, F281
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F281: jmp dword [0x7F040]
    mov ecx, [esi + 0x24]
    push ecx
    jmp near hnf
N281:                                        ; movmm, jpf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N282
    mov eax, 0x1A4
    mov edx, F282
    mov ecx, 2
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    pop eax
F282: mov ebx, [0x7EFFE]
    cmp ecx, ebx
    ret
    jmp near hnf
N282:                                        ; movmp, pfx, cmp ecx, ebx
    mov dword [NEXTA], N283
    mov eax, 0x1A0
    mov edx, F283
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
F283: mov [0x7F040], ebx
    add esp, 4
    push ecx
    jmp near hnf
N283:                                        ; mov16, stpf, add esp, 4
    mov dword [NEXTA], N284
    mov eax, 0x1A8
    mov edx, F284
    mov ecx, 2
    call near pre
    add esp, [esi + 0x17C]
F284: jmp dword [0x7F040]
    pop ecx
    nop
    jmp near hnf
N284:                                        ; addm, jpf, pop ecx
    mov dword [NEXTA], N285
    mov eax, 0x1A0
    mov edx, F285
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    nop
    nop
F285: mov [0x7F040], ebx
    nop
    mov ecx, [esi + 0x90]
    jmp near hnf
N285:                                        ; movm, stpf, nop
    mov dword [NEXTA], N286
    mov eax, 0x1A0
    mov edx, F286
    mov ecx, 7
    call near pre
    nop
    mov esp, [esi + 0x178]
    nop
    nop
F286: cmp ebx, [fs:esi + 0x24]
    pop ecx
    mov ecx, [esi + 0x24]
    jmp near hnf
N286:                                        ; movm, gpa, pop ecx
    mov dword [NEXTA], N287
    mov eax, 0x1A0
    mov edx, F287
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov sp, [esi + 0x178]
F287: fadd dword [fs:esi + 0x20]
    mov [esi + 0x28], ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N287:                                        ; mov16, fgp, mov [esi + 0x28], ecx
    BEGIN
    mov dword [NEXTA], N288
    mov eax, 0x1A8
    mov edx, F288
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
F288: imul ebx, [fs:esi + 0x20]
    mov ecx, [esi + 0x24]
    pop ecx
    jmp near hnf
N288:                                        ; addm, imgp, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N289
    mov eax, 0x1A0
    mov edx, F289
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    nop
    nop
F289: add [0x7F040], ebx
    pop ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N289:                                        ; movm, rmpf, pop ecx
    mov dword [NEXTA], N290
    mov eax, 0x1A0
    mov edx, F290
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F290: movzx ebx, byte [0x7F041]
    mov esp, [esi + 0x17C]
    inc ecx
    jmp near hnf
N290:                                        ; movmm, pfz, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N291
    mov eax, 0x1AC
    mov edx, F291
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    sub esp, [esi + 0x174]
F291: fld qword [0x7F040]
    mov [esi + 0x28], ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N291:                                        ; subm, fqpf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N292
    mov eax, 0x1A8
    mov edx, F292
    mov ecx, 4
    call near pre
    add esp, [esi + 0x17C]
    nop
F292: fadd dword [fs:esi + 0x20]
    add esp, 4
    mov [esi + 0x28], ecx
    jmp near hnf
N292:                                        ; addm, fgp, add esp, 4
    mov dword [NEXTA], N293
    mov eax, 0x19C
    mov edx, F293
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    push eax
F293: imul ebx, [fs:esi + 0x20]
    cmp ecx, ebx
    fchs
    jmp near hnf
N293:                                        ; movmu, imgp, cmp ecx, ebx
    mov dword [NEXTA], N294
    mov eax, 0x1A8
    mov edx, F294
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    add esp, [esi + 0x17C]
F294: add [fs:esi + 0x20], ebx
    cmp ecx, ebx
    fchs
    jmp near hnf
N294:                                        ; addm, rmgp, cmp ecx, ebx
    mov dword [NEXTA], N295
    mov eax, 0x1A4
    mov edx, F295
    mov ecx, 0
    call near pre
    nop
    mov esp, [esi + 0x178]
    pop eax
F295: mov bx, [fs:esi + 0x20]
    pop ecx
    cmp ecx, ebx
    jmp near hnf
N295:                                        ; movmp, gp16, pop ecx
    mov dword [NEXTA], N296
    mov eax, 0x1A4
    mov edx, F296
    mov ecx, 4
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F296: mov ebx, [0x7F040]
    mov [esi + 0x28], ecx
    push ecx
    jmp near hnf
N296:                                        ; movmp, pf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N297
    mov eax, 0x1A0
    mov edx, F297
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F297: push dword [0x7F040]
    fchs
    mov [esi + 0x28], ecx
    jmp near hnf
N297:                                        ; movm, pupf, fchs
    mov dword [NEXTA], N298
    mov eax, 0x1A4
    mov edx, F298
    mov ecx, 4
    call near pre
    nop
    mov esp, [esi + 0x178]
    pop eax
    nop
F298: mov [0x7F040], ebx
    mov ecx, [esi + 0x24]
    inc ecx
    jmp near hnf
N298:                                        ; movmp, stpf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N299
    mov eax, 0x1AC
    mov edx, F299
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    sub esp, [esi + 0x174]
F299: fadd dword [fs:esi + 0x20]
    mov ecx, [esi + 0x90]
    cmp ecx, ebx
    jmp near hnf
N299:                                        ; subm, fgp, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N300
    mov eax, 0x1A0
    mov edx, F300
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov sp, [esi + 0x178]
F300: mov bx, [fs:esi + 0x20]
    mov ecx, [esi + 0x90]
    cmp ecx, ebx
    jmp near hnf
N300:                                        ; mov16, gp16, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N301
    mov eax, 0x1A4
    mov edx, F301
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    pop eax
F301: add ebx, [0x7F040]
    pop ecx
    pop ecx
    jmp near hnf
N301:                                        ; movmp, pfa, pop ecx
    mov dword [NEXTA], N302
    mov eax, 0x1A0
    mov edx, F302
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F302: fadd dword [fs:esi + 0x20]
    jmp short N302
    pop ecx
    jmp near hnf
N302:                                        ; movmm, fgp, jmp short N@
    mov dword [NEXTA], N303
    mov eax, 0x1A4
    mov edx, F303
    mov ecx, 7
    call near pre
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F303: mov bx, [fs:esi + 0x20]
    mov ecx, [esi + 0x90]
    mov [esi + 0x28], ecx
    jmp near hnf
N303:                                        ; movmp, gp16, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N304
    mov eax, 0x1A0
    mov edx, F304
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov sp, [esi + 0x178]
F304: jmp dword [0x7F040]
    jmp short N304
    fchs
    jmp near hnf
N304:                                        ; mov16, jpf, jmp short N@
    mov dword [NEXTA], N305
    mov eax, 0x1A0
    mov edx, F305
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F305: mov ebx, [fs:esi + 0x20]
    fchs
    mov [esi + 0x28], ecx
    jmp near hnf
N305:                                        ; movm, gp, fchs
    mov dword [NEXTA], N306
    mov eax, 0x1AC
    mov edx, F306
    mov ecx, 0
    call near pre
    push ecx
    pop ecx
    sub esp, [esi + 0x174]
F306: imul ebx, [0x7F040]
    ret
    mov ecx, [esi + 0x90]
    jmp near hnf
N306:                                        ; subm, imf, ret
    mov dword [NEXTA], N307
    mov eax, 0x1A0
    mov edx, F307
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0xD0]
    mov sp, [esi + 0x178]
F307: mov ebx, [0x7F040]
    cmp ecx, ebx
    mov esp, [esi + 0x17C]
    jmp near hnf
N307:                                        ; mov16, pf, cmp ecx, ebx
    mov dword [NEXTA], N308
    mov eax, 0x1A0
    mov edx, F308
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F308: push dword [0x7F040]
    nop
    jmp short N308
    jmp near hnf
N308:                                        ; movm, pupf, nop
    mov dword [NEXTA], N309
    mov eax, 0x1AC
    mov edx, F309
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    sub esp, [esi + 0x174]
F309: cmp ebx, [fs:esi + 0x24]
    mov ecx, [esi + 0x24]
    mov ecx, [esi + 0x90]
    jmp near hnf
N309:                                        ; subm, gpa, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N310
    mov eax, 0x19C
    mov edx, F310
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    push eax
F310: mov [fs:esi + 0x20], ebx
    inc ecx
    nop
    jmp near hnf
N310:                                        ; movmu, stgp, inc ecx
    mov dword [NEXTA], N311
    mov eax, 0x1A0
    mov edx, F311
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    nop
    nop
F311: mov bx, [fs:esi + 0x20]
    mov [esi + 0x28], ecx
    mov esp, [esi + 0x17C]
    jmp near hnf
N311:                                        ; movm, gp16, mov [esi + 0x28], ecx
    mov dword [NEXTA], N312
    mov eax, 0x1A0
    mov edx, F312
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
    nop
F312: mov ebx, [0x7F040]
    mov [esi + 0x28], ecx
    mov esp, [esi + 0x17C]
    jmp near hnf
N312:                                        ; movmm, pf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N313
    mov eax, 0x1AC
    mov edx, F313
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    sub esp, [esi + 0x174]
F313: imul ebx, [0x7F040]
    mov [esi + 0x28], ecx
    push ecx
    jmp near hnf
N313:                                        ; subm, imf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N314
    mov eax, 0x1A0
    mov edx, F314
    mov ecx, 3
    call near pre
    push ecx
    pop ecx
    mov sp, [esi + 0x178]
F314: imul ebx, [fs:esi + 0x20]
    add esp, 4
    mov ecx, [esi + 0x90]
    jmp near hnf
N314:                                        ; mov16, imgp, add esp, 4
    mov dword [NEXTA], N315
    mov eax, 0x1A4
    mov edx, F315
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    pop eax
F315: add ebx, [0x7F040]
    mov esp, [esi + 0x17C]
    mov ecx, [esi + 0x24]
    jmp near hnf
N315:                                        ; movmp, pfa, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N316
    mov eax, 0x1A4
    mov edx, F316
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    pop eax
F316: push dword [0x7F040]
    mov ecx, [esi + 0x90]
    mov [esi + 0x28], ecx
    jmp near hnf
N316:                                        ; movmp, pupf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N317
    mov eax, 0x1A0
    mov edx, F317
    mov ecx, 6
    call near pre
    push ecx
    pop ecx
    mov sp, [esi + 0x178]
F317: fld dword [0x7F040]
    fchs
    jmp short N317
    jmp near hnf
N317:                                        ; mov16, fpf, fchs
    mov dword [NEXTA], N318
    mov eax, 0x1A0
    mov edx, F318
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov sp, [esi + 0x178]
F318: jmp dword [0x7F040]
    pop ecx
    nop
    jmp near hnf
N318:                                        ; mov16, jpf, pop ecx
    mov dword [NEXTA], N319
    mov eax, 0x19C
    mov edx, F319
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    push eax
F319: push dword [fs:esi + 0x20]
    mov ecx, [esi + 0x90]
    pop ecx
    jmp near hnf
N319:                                        ; movmu, pugp, mov ecx, [esi + 0x90]
    BEGIN
    mov dword [NEXTA], N320
    mov eax, 0x1A0
    mov edx, F320
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F320: add [fs:esi + 0x20], ebx
    inc ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N320:                                        ; movm, rmgp, inc ecx
    mov dword [NEXTA], N321
    mov eax, 0x1A0
    mov edx, F321
    mov ecx, 3
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F321: add [fs:esi + 0x20], ebx
    mov [esi + 0x28], ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N321:                                        ; movmm, rmgp, mov [esi + 0x28], ecx
    mov dword [NEXTA], N322
    mov eax, 0x1AC
    mov edx, F322
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    sub esp, [esi + 0x174]
F322: fadd dword [fs:esi + 0x20]
    cmp ecx, ebx
    mov esp, [esi + 0x17C]
    jmp near hnf
N322:                                        ; subm, fgp, cmp ecx, ebx
    mov dword [NEXTA], N323
    mov eax, 0x19C
    mov edx, F323
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    push eax
F323: mov [0x7F040], ebx
    add esp, 4
    mov ecx, [esi + 0x90]
    jmp near hnf
N323:                                        ; movmu, stpf, add esp, 4
    mov dword [NEXTA], N324
    mov eax, 0x1A4
    mov edx, F324
    mov ecx, 2
    call near pre
    nop
    mov esp, [esi + 0x178]
    pop eax
F324: add [0x7F040], ebx
    mov [esi + 0x28], ecx
    jmp short N324
    jmp near hnf
N324:                                        ; movmp, rmpf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N325
    mov eax, 0x1A8
    mov edx, F325
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
F325: add [fs:esi + 0x20], ebx
    ret
    pop ecx
    jmp near hnf
N325:                                        ; addm, rmgp, ret
    mov dword [NEXTA], N326
    mov eax, 0x1A0
    mov edx, F326
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov sp, [esi + 0x178]
F326: fld dword [0x7F040]
    ret
    cmp ecx, ebx
    jmp near hnf
N326:                                        ; mov16, fpf, ret
    mov dword [NEXTA], N327
    mov eax, 0x1A8
    mov edx, F327
    mov ecx, 1
    call near pre
    add esp, [esi + 0x17C]
F327: xchg ebx, [0x7F040]
    cmp ecx, ebx
    mov [esi + 0x28], ecx
    jmp near hnf
N327:                                        ; addm, xpf, cmp ecx, ebx
    mov dword [NEXTA], N328
    mov eax, 0x19C
    mov edx, F328
    mov ecx, 0
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    push eax
F328: add [fs:esi + 0x20], ebx
    push ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N328:                                        ; movmu, rmgp, push ecx
    mov dword [NEXTA], N329
    mov eax, 0x1A0
    mov edx, F329
    mov ecx, 0
    call near pre
    nop
    mov esp, [esi + 0x178]
F329: mov ebx, [0x7F040]
    nop
    fchs
    jmp near hnf
N329:                                        ; movm, pf, nop
    mov dword [NEXTA], N330
    mov eax, 0x1A0
    mov edx, F330
    mov ecx, 7
    call near pre
    nop
    mov esp, [esi + 0x178]
F330: imul ebx, [fs:esi + 0x20]
    cmp ecx, ebx
    mov ecx, [esi + 0x90]
    jmp near hnf
N330:                                        ; movm, imgp, cmp ecx, ebx
    mov dword [NEXTA], N331
    mov eax, 0x1A0
    mov edx, F331
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F331: push dword [0x7F040]
    mov ecx, [esi + 0x90]
    jmp short N331
    jmp near hnf
N331:                                        ; movmm, pupf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N332
    mov eax, 0x1A4
    mov edx, F332
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    pop eax
F332: xchg ebx, [0x7F040]
    mov esp, [esi + 0x17C]
    mov ecx, [esi + 0x90]
    jmp near hnf
N332:                                        ; movmp, xpf, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N333
    mov eax, 0x1A8
    mov edx, F333
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
    nop
F333: movzx ebx, byte [0x7F041]
    fchs
    cmp ecx, ebx
    jmp near hnf
N333:                                        ; addm, pfz, fchs
    mov dword [NEXTA], N334
    mov eax, 0x1A0
    mov edx, F334
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov sp, [esi + 0x178]
    nop
F334: mov ebx, [0x7F040]
    ret
    mov [esi + 0x28], ecx
    jmp near hnf
N334:                                        ; mov16, pf, ret
    mov dword [NEXTA], N335
    mov eax, 0x1A0
    mov edx, F335
    mov ecx, 4
    call near pre
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
    nop
F335: xchg ebx, [0x7F040]
    nop
    inc ecx
    jmp near hnf
N335:                                        ; movmm, xpf, nop
    mov dword [NEXTA], N336
    mov eax, 0x1AC
    mov edx, F336
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    sub esp, [esi + 0x174]
F336: add ebx, [0x7F040]
    jmp short N336
    jmp short N336
    jmp near hnf
N336:                                        ; subm, pfa, jmp short N@
    mov dword [NEXTA], N337
    mov eax, 0x19C
    mov edx, F337
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    push eax
F337: imul ebx, [fs:esi + 0x20]
    add esp, 4
    add esp, 4
    jmp near hnf
N337:                                        ; movmu, imgp, add esp, 4
    mov dword [NEXTA], N338
    mov eax, 0x1A0
    mov edx, F338
    mov ecx, 5
    call near pre
    push ecx
    pop ecx
    mov sp, [esi + 0x178]
    nop
F338: mov bx, [fs:esi + 0x20]
    fchs
    jmp short N338
    jmp near hnf
N338:                                        ; mov16, gp16, fchs
    mov dword [NEXTA], N339
    mov eax, 0x1A0
    mov edx, F339
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov sp, [esi + 0x178]
F339: mov [fs:esi + 0x20], ebx
    add esp, 4
    mov ecx, [esi + 0x90]
    jmp near hnf
N339:                                        ; mov16, stgp, add esp, 4
    mov dword [NEXTA], N340
    mov eax, 0x1A0
    mov edx, F340
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
F340: mov [0x7F040], ebx
    mov ecx, [esi + 0x90]
    jmp short N340
    jmp near hnf
N340:                                        ; movm, stpf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N341
    mov eax, 0x1A0
    mov edx, F341
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F341: fadd dword [fs:esi + 0x20]
    cmp ecx, ebx
    ret
    jmp near hnf
N341:                                        ; movm, fgp, cmp ecx, ebx
    mov dword [NEXTA], N342
    mov eax, 0x1A0
    mov edx, F342
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F342: fld dword [0x7F040]
    inc ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N342:                                        ; movmm, fpf, inc ecx
    mov dword [NEXTA], N343
    mov eax, 0x1AC
    mov edx, F343
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    sub esp, [esi + 0x174]
F343: push dword [0x7F040]
    push ecx
    cmp ecx, ebx
    jmp near hnf
N343:                                        ; subm, pupf, push ecx
    mov dword [NEXTA], N344
    mov eax, 0x1AC
    mov edx, F344
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    sub esp, [esi + 0x174]
    nop
F344: mov [fs:esi + 0x20], ebx
    add esp, 4
    push ecx
    jmp near hnf
N344:                                        ; subm, stgp, add esp, 4
    mov dword [NEXTA], N345
    mov eax, 0x1A4
    mov edx, F345
    mov ecx, 6
    call near pre
    mov esp, [esi + 0x178]
    pop eax
    nop
F345: pop dword [0x7F040]
    fchs
    jmp short N345
    jmp near hnf
N345:                                        ; movmp, popf, fchs
    mov dword [NEXTA], N346
    mov eax, 0x1AC
    mov edx, F346
    mov ecx, 5
    call near pre
    sub esp, [esi + 0x174]
F346: xchg ebx, [0x7F040]
    cmp ecx, ebx
    mov esp, [esi + 0x17C]
    jmp near hnf
N346:                                        ; subm, xpf, cmp ecx, ebx
    mov dword [NEXTA], N347
    mov eax, 0x1AC
    mov edx, F347
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    sub esp, [esi + 0x174]
    nop
F347: add [fs:esi + 0x20], ebx
    push ecx
    ret
    jmp near hnf
N347:                                        ; subm, rmgp, push ecx
    mov dword [NEXTA], N348
    mov eax, 0x1A0
    mov edx, F348
    mov ecx, 4
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    nop
    nop
F348: mov [fs:esi + 0x20], ebx
    mov [esi + 0x28], ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N348:                                        ; movm, stgp, mov [esi + 0x28], ecx
    mov dword [NEXTA], N349
    mov eax, 0x1A0
    mov edx, F349
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F349: add [0x7F040], ebx
    pop ecx
    mov ecx, [esi + 0x24]
    jmp near hnf
N349:                                        ; movmm, rmpf, pop ecx
    mov dword [NEXTA], N350
    mov eax, 0x1A0
    mov edx, F350
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    nop
    nop
F350: imul ebx, [0x7F040]
    pop ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N350:                                        ; movm, imf, pop ecx
    mov dword [NEXTA], N351
    mov eax, 0x1A0
    mov edx, F351
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
F351: movzx ebx, byte [0x7F041]
    nop
    pop ecx
    jmp near hnf
N351:                                        ; movm, pfz, nop
    BEGIN
    mov dword [NEXTA], N352
    mov eax, 0x1A8
    mov edx, F352
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
    nop
    nop
F352: add [0x7F040], ebx
    jmp short N352
    add esp, 4
    jmp near hnf
N352:                                        ; addm, rmpf, jmp short N@
    mov dword [NEXTA], N353
    mov eax, 0x1A0
    mov edx, F353
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F353: add ebx, [0x7F040]
    mov ecx, [esi + 0x24]
    mov ecx, [esi + 0x90]
    jmp near hnf
N353:                                        ; movm, pfa, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N354
    mov eax, 0x1A0
    mov edx, F354
    mov ecx, 5
    call near pre
    mov esp, [esi + 0x178]
    nop
F354: mov ebx, [0x7EFFE]
    mov [esi + 0x28], ecx
    add esp, 4
    jmp near hnf
N354:                                        ; movm, pfx, mov [esi + 0x28], ecx
    mov dword [NEXTA], N355
    mov eax, 0x1A0
    mov edx, F355
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F355: imul ebx, [fs:esi + 0x20]
    fchs
    mov esp, [esi + 0x17C]
    jmp near hnf
N355:                                        ; movm, imgp, fchs
    mov dword [NEXTA], N356
    mov eax, 0x1A0
    mov edx, F356
    mov ecx, 7
    call near pre
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F356: push dword [0x7F040]
    mov ecx, [esi + 0x90]
    inc ecx
    jmp near hnf
N356:                                        ; movmm, pupf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N357
    mov eax, 0x1A8
    mov edx, F357
    mov ecx, 4
    call near pre
    add esp, [esi + 0x17C]
F357: push dword [fs:esi + 0x20]
    push ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N357:                                        ; addm, pugp, push ecx
    mov dword [NEXTA], N358
    mov eax, 0x1A8
    mov edx, F358
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    add esp, [esi + 0x17C]
    nop
F358: cmp ebx, [fs:esi + 0x24]
    pop ecx
    jmp short N358
    jmp near hnf
N358:                                        ; addm, gpa, pop ecx
    mov dword [NEXTA], N359
    mov eax, 0x1A0
    mov edx, F359
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F359: jmp dword [0x7F040]
    jmp short N359
    fchs
    jmp near hnf
N359:                                        ; movmm, jpf, jmp short N@
    mov dword [NEXTA], N360
    mov eax, 0x1A4
    mov edx, F360
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F360: add [0x7F040], ebx
    pop ecx
    jmp short N360
    jmp near hnf
N360:                                        ; movmp, rmpf, pop ecx
    mov dword [NEXTA], N361
    mov eax, 0x1A8
    mov edx, F361
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0x30]
    add esp, [esi + 0x17C]
F361: mov [0x7F040], ebx
    jmp short N361
    inc ecx
    jmp near hnf
N361:                                        ; addm, stpf, jmp short N@
    mov dword [NEXTA], N362
    mov eax, 0x1A0
    mov edx, F362
    mov ecx, 5
    call near pre
    mov esp, [esi + 0x178]
F362: mov ebx, [0x7EFFE]
    inc ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N362:                                        ; movm, pfx, inc ecx
    mov dword [NEXTA], N363
    mov eax, 0x1A0
    mov edx, F363
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    nop
F363: add ebx, [0x7F040]
    cmp ecx, ebx
    mov ecx, [esi + 0x24]
    jmp near hnf
N363:                                        ; movm, pfa, cmp ecx, ebx
    mov dword [NEXTA], N364
    mov eax, 0x1A8
    mov edx, F364
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    add esp, [esi + 0x17C]
F364: mov [0x7F040], ebx
    add esp, 4
    cmp ecx, ebx
    jmp near hnf
N364:                                        ; addm, stpf, add esp, 4
    mov dword [NEXTA], N365
    mov eax, 0x1A0
    mov edx, F365
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
    nop
F365: fld qword [0x7F040]
    jmp short N365
    jmp short N365
    jmp near hnf
N365:                                        ; mov16, fqpf, jmp short N@
    mov dword [NEXTA], N366
    mov eax, 0x1A4
    mov edx, F366
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    pop eax
F366: imul ebx, [fs:esi + 0x20]
    nop
    push ecx
    jmp near hnf
N366:                                        ; movmp, imgp, nop
    mov dword [NEXTA], N367
    mov eax, 0x1A0
    mov edx, F367
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
F367: mov [0x7F040], ebx
    mov esp, [esi + 0x17C]
    pop ecx
    jmp near hnf
N367:                                        ; movm, stpf, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N368
    mov eax, 0x1A0
    mov edx, F368
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
F368: mov [fs:esi + 0x20], ebx
    ret
    mov ecx, [esi + 0x90]
    jmp near hnf
N368:                                        ; movm, stgp, ret
    mov dword [NEXTA], N369
    mov eax, 0x1A0
    mov edx, F369
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F369: add [0x7F040], ebx
    inc ecx
    cmp ecx, ebx
    jmp near hnf
N369:                                        ; movmm, rmpf, inc ecx
    mov dword [NEXTA], N370
    mov eax, 0x1A0
    mov edx, F370
    mov ecx, 2
    call near pre
    push ecx
    pop ecx
    mov sp, [esi + 0x178]
F370: push dword [fs:esi + 0x20]
    fchs
    mov esp, [esi + 0x17C]
    jmp near hnf
N370:                                        ; mov16, pugp, fchs
    mov dword [NEXTA], N371
    mov eax, 0x1A8
    mov edx, F371
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
F371: mov [fs:esi + 0x20], ebx
    mov esp, [esi + 0x17C]
    add esp, 4
    jmp near hnf
N371:                                        ; addm, stgp, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N372
    mov eax, 0x1AC
    mov edx, F372
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0x30]
    sub esp, [esi + 0x174]
F372: add [0x7F040], ebx
    mov [esi + 0x28], ecx
    cmp ecx, ebx
    jmp near hnf
N372:                                        ; subm, rmpf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N373
    mov eax, 0x1A4
    mov edx, F373
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F373: movzx ebx, byte [0x7F041]
    add esp, 4
    pop ecx
    jmp near hnf
N373:                                        ; movmp, pfz, add esp, 4
    mov dword [NEXTA], N374
    mov eax, 0x1A4
    mov edx, F374
    mov ecx, 7
    call near pre
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F374: push dword [0x7F040]
    mov [esi + 0x28], ecx
    jmp short N374
    jmp near hnf
N374:                                        ; movmp, pupf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N375
    mov eax, 0x1AC
    mov edx, F375
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    sub esp, [esi + 0x174]
F375: movzx ebx, byte [0x7F041]
    push ecx
    jmp short N375
    jmp near hnf
N375:                                        ; subm, pfz, push ecx
    mov dword [NEXTA], N376
    mov eax, 0x1A0
    mov edx, F376
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F376: mov ebx, [fs:esi + 0x20]
    inc ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N376:                                        ; movmm, gp, inc ecx
    mov dword [NEXTA], N377
    mov eax, 0x1A0
    mov edx, F377
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F377: imul ebx, [fs:esi + 0x20]
    add esp, 4
    push ecx
    jmp near hnf
N377:                                        ; movmm, imgp, add esp, 4
    mov dword [NEXTA], N378
    mov eax, 0x1A0
    mov edx, F378
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    mov sp, [esi + 0x178]
    nop
    nop
F378: mov bx, [fs:esi + 0x20]
    ret
    ret
    jmp near hnf
N378:                                        ; mov16, gp16, ret
    mov dword [NEXTA], N379
    mov eax, 0x1A0
    mov edx, F379
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
    nop
F379: mov ebx, [fs:esi + 0x20]
    inc ecx
    fchs
    jmp near hnf
N379:                                        ; movmm, gp, inc ecx
    mov dword [NEXTA], N380
    mov eax, 0x1A8
    mov edx, F380
    mov ecx, 5
    call near pre
    push ecx
    pop ecx
    add esp, [esi + 0x17C]
F380: pop dword [0x7F040]
    push ecx
    nop
    jmp near hnf
N380:                                        ; addm, popf, push ecx
    mov dword [NEXTA], N381
    mov eax, 0x1A0
    mov edx, F381
    mov ecx, 4
    call near pre
    mov esp, [esi + 0x178]
F381: pop dword [0x7F040]
    mov ecx, [esi + 0x24]
    ret
    jmp near hnf
N381:                                        ; movm, popf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N382
    mov eax, 0x1A8
    mov edx, F382
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    add esp, [esi + 0x17C]
F382: mov ebx, [fs:esi + 0x20]
    ret
    add esp, 4
    jmp near hnf
N382:                                        ; addm, gp, ret
    mov dword [NEXTA], N383
    mov eax, 0x1A4
    mov edx, F383
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    pop eax
F383: add [fs:esi + 0x20], ebx
    mov esp, [esi + 0x17C]
    jmp short N383
    jmp near hnf
N383:                                        ; movmp, rmgp, mov esp, [esi + 0x17C]
    BEGIN
    mov dword [NEXTA], N384
    mov eax, 0x1A0
    mov edx, F384
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F384: cmp ebx, [fs:esi + 0x24]
    mov [esi + 0x28], ecx
    jmp short N384
    jmp near hnf
N384:                                        ; movmm, gpa, mov [esi + 0x28], ecx
    mov dword [NEXTA], N385
    mov eax, 0x1A0
    mov edx, F385
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0xD0]
    mov sp, [esi + 0x178]
    nop
F385: imul ebx, [fs:esi + 0x20]
    mov ecx, [esi + 0x24]
    nop
    jmp near hnf
N385:                                        ; mov16, imgp, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N386
    mov eax, 0x1A0
    mov edx, F386
    mov ecx, 5
    call near pre
    mov esp, [esi + 0x178]
F386: mov [0x7F040], ebx
    cmp ecx, ebx
    add esp, 4
    jmp near hnf
N386:                                        ; movm, stpf, cmp ecx, ebx
    mov dword [NEXTA], N387
    mov eax, 0x1A4
    mov edx, F387
    mov ecx, 0
    call near pre
    nop
    mov esp, [esi + 0x178]
    pop eax
F387: pop dword [0x7F040]
    fchs
    cmp ecx, ebx
    jmp near hnf
N387:                                        ; movmp, popf, fchs
    mov dword [NEXTA], N388
    mov eax, 0x1A0
    mov edx, F388
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov sp, [esi + 0x178]
    nop
    nop
F388: imul ebx, [0x7F040]
    mov ecx, [esi + 0x24]
    pop ecx
    jmp near hnf
N388:                                        ; mov16, imf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N389
    mov eax, 0x19C
    mov edx, F389
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    push eax
    nop
    nop
F389: jmp dword [0x7F040]
    cmp ecx, ebx
    nop
    jmp near hnf
N389:                                        ; movmu, jpf, cmp ecx, ebx
    mov dword [NEXTA], N390
    mov eax, 0x1A8
    mov edx, F390
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    add esp, [esi + 0x17C]
F390: imul ebx, [fs:esi + 0x20]
    nop
    fchs
    jmp near hnf
N390:                                        ; addm, imgp, nop
    mov dword [NEXTA], N391
    mov eax, 0x19C
    mov edx, F391
    mov ecx, 3
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    push eax
F391: push dword [fs:esi + 0x20]
    pop ecx
    nop
    jmp near hnf
N391:                                        ; movmu, pugp, pop ecx
    mov dword [NEXTA], N392
    mov eax, 0x1AC
    mov edx, F392
    mov ecx, 7
    call near pre
    sub esp, [esi + 0x174]
F392: fld dword [0x7F040]
    push ecx
    fchs
    jmp near hnf
N392:                                        ; subm, fpf, push ecx
    mov dword [NEXTA], N393
    mov eax, 0x1A0
    mov edx, F393
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov sp, [esi + 0x178]
F393: pop dword [0x7F040]
    mov esp, [esi + 0x17C]
    fchs
    jmp near hnf
N393:                                        ; mov16, popf, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N394
    mov eax, 0x1AC
    mov edx, F394
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0x30]
    sub esp, [esi + 0x174]
F394: xchg ebx, [0x7F040]
    cmp ecx, ebx
    mov esp, [esi + 0x17C]
    jmp near hnf
N394:                                        ; subm, xpf, cmp ecx, ebx
    mov dword [NEXTA], N395
    mov eax, 0x1A0
    mov edx, F395
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
    nop
F395: mov bx, [fs:esi + 0x20]
    mov ecx, [esi + 0x24]
    nop
    jmp near hnf
N395:                                        ; movmm, gp16, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N396
    mov eax, 0x1A0
    mov edx, F396
    mov ecx, 5
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
F396: mov bx, [fs:esi + 0x20]
    mov ecx, [esi + 0x90]
    jmp short N396
    jmp near hnf
N396:                                        ; movm, gp16, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N397
    mov eax, 0x1A4
    mov edx, F397
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    pop eax
F397: mov ebx, [fs:esi + 0x20]
    fchs
    mov ecx, [esi + 0x24]
    jmp near hnf
N397:                                        ; movmp, gp, fchs
    mov dword [NEXTA], N398
    mov eax, 0x1AC
    mov edx, F398
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    sub esp, [esi + 0x174]
F398: add ebx, [0x7F040]
    mov esp, [esi + 0x17C]
    add esp, 4
    jmp near hnf
N398:                                        ; subm, pfa, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N399
    mov eax, 0x1A0
    mov edx, F399
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0x30]
    mov sp, [esi + 0x178]
F399: mov ebx, [0x7F040]
    inc ecx
    fchs
    jmp near hnf
N399:                                        ; mov16, pf, inc ecx
    mov dword [NEXTA], N400
    mov eax, 0x1A8
    mov edx, F400
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0xD0]
    add esp, [esi + 0x17C]
F400: movzx ebx, byte [0x7F041]
    push ecx
    fchs
    jmp near hnf
N400:                                        ; addm, pfz, push ecx
    mov dword [NEXTA], N401
    mov eax, 0x1A0
    mov edx, F401
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov sp, [esi + 0x178]
F401: push dword [0x7F040]
    nop
    add esp, 4
    jmp near hnf
N401:                                        ; mov16, pupf, nop
    mov dword [NEXTA], N402
    mov eax, 0x1A0
    mov edx, F402
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0x30]
    mov sp, [esi + 0x178]
F402: movzx ebx, byte [0x7F041]
    ret
    mov ecx, [esi + 0x24]
    jmp near hnf
N402:                                        ; mov16, pfz, ret
    mov dword [NEXTA], N403
    mov eax, 0x1A0
    mov edx, F403
    mov ecx, 4
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
F403: fld qword [0x7F040]
    fchs
    add esp, 4
    jmp near hnf
N403:                                        ; movm, fqpf, fchs
    mov dword [NEXTA], N404
    mov eax, 0x1A0
    mov edx, F404
    mov ecx, 1
    call near pre
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F404: add [fs:esi + 0x20], ebx
    pop ecx
    nop
    jmp near hnf
N404:                                        ; movmm, rmgp, pop ecx
    mov dword [NEXTA], N405
    mov eax, 0x1A0
    mov edx, F405
    mov ecx, 7
    call near pre
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
    nop
F405: jmp dword [0x7F040]
    mov ecx, [esi + 0x24]
    mov ecx, [esi + 0x90]
    jmp near hnf
N405:                                        ; movmm, jpf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N406
    mov eax, 0x1A8
    mov edx, F406
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
F406: mov ebx, [fs:esi + 0x20]
    cmp ecx, ebx
    inc ecx
    jmp near hnf
N406:                                        ; addm, gp, cmp ecx, ebx
    mov dword [NEXTA], N407
    mov eax, 0x1A0
    mov edx, F407
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
F407: mov ebx, [0x7EFFE]
    cmp ecx, ebx
    pop ecx
    jmp near hnf
N407:                                        ; movm, pfx, cmp ecx, ebx
    mov dword [NEXTA], N408
    mov eax, 0x1A0
    mov edx, F408
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F408: mov ebx, [fs:esi + 0x20]
    inc ecx
    jmp short N408
    jmp near hnf
N408:                                        ; movmm, gp, inc ecx
    mov dword [NEXTA], N409
    mov eax, 0x1A0
    mov edx, F409
    mov ecx, 4
    call near pre
    mov esp, [esi + 0x178]
F409: add [0x7F040], ebx
    inc ecx
    ret
    jmp near hnf
N409:                                        ; movm, rmpf, inc ecx
    mov dword [NEXTA], N410
    mov eax, 0x1A0
    mov edx, F410
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F410: mov ebx, [fs:esi + 0x20]
    inc ecx
    pop ecx
    jmp near hnf
N410:                                        ; movmm, gp, inc ecx
    mov dword [NEXTA], N411
    mov eax, 0x1AC
    mov edx, F411
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    sub esp, [esi + 0x174]
F411: cmp ebx, [fs:esi + 0x24]
    jmp short N411
    mov ecx, [esi + 0x90]
    jmp near hnf
N411:                                        ; subm, gpa, jmp short N@
    mov dword [NEXTA], N412
    mov eax, 0x1A0
    mov edx, F412
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F412: mov ebx, [fs:esi + 0x20]
    ret
    nop
    jmp near hnf
N412:                                        ; movm, gp, ret
    mov dword [NEXTA], N413
    mov eax, 0x1A0
    mov edx, F413
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F413: mov ebx, [fs:esi + 0x20]
    pop ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N413:                                        ; movm, gp, pop ecx
    mov dword [NEXTA], N414
    mov eax, 0x1A0
    mov edx, F414
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
F414: imul ebx, [0x7F040]
    push ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N414:                                        ; mov16, imf, push ecx
    mov dword [NEXTA], N415
    mov eax, 0x1AC
    mov edx, F415
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0x30]
    sub esp, [esi + 0x174]
    nop
F415: fld dword [0x7F040]
    ret
    nop
    jmp near hnf
N415:                                        ; subm, fpf, ret
    BEGIN
    mov dword [NEXTA], N416
    mov eax, 0x19C
    mov edx, F416
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    push eax
    nop
    nop
F416: fadd dword [fs:esi + 0x20]
    mov [esi + 0x28], ecx
    mov ecx, [esi + 0x24]
    jmp near hnf
N416:                                        ; movmu, fgp, mov [esi + 0x28], ecx
    mov dword [NEXTA], N417
    mov eax, 0x1A0
    mov edx, F417
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0x30]
    mov sp, [esi + 0x178]
    nop
    nop
F417: fld qword [0x7F040]
    mov [esi + 0x28], ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N417:                                        ; mov16, fqpf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N418
    mov eax, 0x1A4
    mov edx, F418
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    pop eax
F418: fadd dword [fs:esi + 0x20]
    inc ecx
    jmp short N418
    jmp near hnf
N418:                                        ; movmp, fgp, inc ecx
    mov dword [NEXTA], N419
    mov eax, 0x1A0
    mov edx, F419
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
    nop
F419: fld dword [0x7F040]
    jmp short N419
    mov ecx, [esi + 0x90]
    jmp near hnf
N419:                                        ; mov16, fpf, jmp short N@
    mov dword [NEXTA], N420
    mov eax, 0x19C
    mov edx, F420
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    push eax
F420: fadd dword [fs:esi + 0x20]
    jmp short N420
    fchs
    jmp near hnf
N420:                                        ; movmu, fgp, jmp short N@
    mov dword [NEXTA], N421
    mov eax, 0x1A0
    mov edx, F421
    mov ecx, 0
    call near pre
    nop
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F421: fld dword [0x7F040]
    pop ecx
    fchs
    jmp near hnf
N421:                                        ; movmm, fpf, pop ecx
    mov dword [NEXTA], N422
    mov eax, 0x1A8
    mov edx, F422
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0x30]
    add esp, [esi + 0x17C]
F422: mov bx, [fs:esi + 0x20]
    fchs
    add esp, 4
    jmp near hnf
N422:                                        ; addm, gp16, fchs
    mov dword [NEXTA], N423
    mov eax, 0x1A0
    mov edx, F423
    mov ecx, 3
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
F423: cmp ebx, [fs:esi + 0x24]
    push ecx
    mov ecx, [esi + 0x24]
    jmp near hnf
N423:                                        ; movm, gpa, push ecx
    mov dword [NEXTA], N424
    mov eax, 0x1AC
    mov edx, F424
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    sub esp, [esi + 0x174]
    nop
    nop
F424: cmp ebx, [fs:esi + 0x24]
    mov ecx, [esi + 0x24]
    jmp short N424
    jmp near hnf
N424:                                        ; subm, gpa, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N425
    mov eax, 0x1A8
    mov edx, F425
    mov ecx, 6
    call near pre
    push ecx
    pop ecx
    add esp, [esi + 0x17C]
F425: push dword [0x7F040]
    mov ecx, [esi + 0x24]
    mov ecx, [esi + 0x90]
    jmp near hnf
N425:                                        ; addm, pupf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N426
    mov eax, 0x1A0
    mov edx, F426
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F426: pop dword [0x7F040]
    pop ecx
    push ecx
    jmp near hnf
N426:                                        ; movmm, popf, pop ecx
    mov dword [NEXTA], N427
    mov eax, 0x1AC
    mov edx, F427
    mov ecx, 5
    call near pre
    sub esp, [esi + 0x174]
F427: fld qword [0x7F040]
    ret
    nop
    jmp near hnf
N427:                                        ; subm, fqpf, ret
    mov dword [NEXTA], N428
    mov eax, 0x1A0
    mov edx, F428
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
F428: add ebx, [0x7F040]
    nop
    mov ecx, [esi + 0x90]
    jmp near hnf
N428:                                        ; mov16, pfa, nop
    mov dword [NEXTA], N429
    mov eax, 0x1A4
    mov edx, F429
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    pop eax
    nop
F429: add [0x7F040], ebx
    jmp short N429
    fchs
    jmp near hnf
N429:                                        ; movmp, rmpf, jmp short N@
    mov dword [NEXTA], N430
    mov eax, 0x1A0
    mov edx, F430
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F430: imul ebx, [fs:esi + 0x20]
    cmp ecx, ebx
    mov ecx, [esi + 0x90]
    jmp near hnf
N430:                                        ; movmm, imgp, cmp ecx, ebx
    mov dword [NEXTA], N431
    mov eax, 0x1A0
    mov edx, F431
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
F431: add [fs:esi + 0x20], ebx
    push ecx
    inc ecx
    jmp near hnf
N431:                                        ; mov16, rmgp, push ecx
    mov dword [NEXTA], N432
    mov eax, 0x1A0
    mov edx, F432
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
F432: jmp dword [0x7F040]
    cmp ecx, ebx
    mov ecx, [esi + 0x90]
    jmp near hnf
N432:                                        ; movm, jpf, cmp ecx, ebx
    mov dword [NEXTA], N433
    mov eax, 0x1A0
    mov edx, F433
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    nop
    nop
F433: mov ebx, [0x7EFFE]
    cmp ecx, ebx
    mov ecx, [esi + 0x24]
    jmp near hnf
N433:                                        ; movm, pfx, cmp ecx, ebx
    mov dword [NEXTA], N434
    mov eax, 0x19C
    mov edx, F434
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    push eax
F434: fld dword [0x7F040]
    pop ecx
    mov esp, [esi + 0x17C]
    jmp near hnf
N434:                                        ; movmu, fpf, pop ecx
    mov dword [NEXTA], N435
    mov eax, 0x1A8
    mov edx, F435
    mov ecx, 7
    call near pre
    add esp, [esi + 0x17C]
F435: fld dword [0x7F040]
    push ecx
    fchs
    jmp near hnf
N435:                                        ; addm, fpf, push ecx
    mov dword [NEXTA], N436
    mov eax, 0x1A8
    mov edx, F436
    mov ecx, 5
    call near pre
    nop
    add esp, [esi + 0x17C]
F436: mov ebx, [0x7EFFE]
    mov ecx, [esi + 0x90]
    add esp, 4
    jmp near hnf
N436:                                        ; addm, pfx, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N437
    mov eax, 0x1A4
    mov edx, F437
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F437: mov ebx, [fs:esi + 0x20]
    fchs
    pop ecx
    jmp near hnf
N437:                                        ; movmp, gp, fchs
    mov dword [NEXTA], N438
    mov eax, 0x1A0
    mov edx, F438
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov sp, [esi + 0x178]
    nop
F438: mov bx, [fs:esi + 0x20]
    mov esp, [esi + 0x17C]
    ret
    jmp near hnf
N438:                                        ; mov16, gp16, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N439
    mov eax, 0x1A8
    mov edx, F439
    mov ecx, 7
    call near pre
    push ecx
    pop ecx
    add esp, [esi + 0x17C]
    nop
    nop
F439: push dword [0x7F040]
    pop ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N439:                                        ; addm, pupf, pop ecx
    mov dword [NEXTA], N440
    mov eax, 0x1A0
    mov edx, F440
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F440: push dword [0x7F040]
    mov ecx, [esi + 0x90]
    pop ecx
    jmp near hnf
N440:                                        ; movmm, pupf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N441
    mov eax, 0x19C
    mov edx, F441
    mov ecx, 6
    call near pre
    nop
    mov esp, [esi + 0x178]
    push eax
F441: pop dword [0x7F040]
    nop
    inc ecx
    jmp near hnf
N441:                                        ; movmu, popf, nop
    mov dword [NEXTA], N442
    mov eax, 0x1A0
    mov edx, F442
    mov ecx, 5
    call near pre
    mov esp, [esi + 0x178]
F442: add [fs:esi + 0x20], ebx
    cmp ecx, ebx
    mov ecx, [esi + 0x90]
    jmp near hnf
N442:                                        ; movm, rmgp, cmp ecx, ebx
    mov dword [NEXTA], N443
    mov eax, 0x1A0
    mov edx, F443
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F443: cmp ebx, [fs:esi + 0x24]
    ret
    push ecx
    jmp near hnf
N443:                                        ; movmm, gpa, ret
    mov dword [NEXTA], N444
    mov eax, 0x1A0
    mov edx, F444
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    nop
    nop
F444: add ebx, [0x7F040]
    mov [esi + 0x28], ecx
    ret
    jmp near hnf
N444:                                        ; movm, pfa, mov [esi + 0x28], ecx
    mov dword [NEXTA], N445
    mov eax, 0x1A0
    mov edx, F445
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov sp, [esi + 0x178]
    nop
    nop
F445: mov ebx, [0x7F040]
    fchs
    jmp short N445
    jmp near hnf
N445:                                        ; mov16, pf, fchs
    mov dword [NEXTA], N446
    mov eax, 0x1A4
    mov edx, F446
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F446: jmp dword [0x7F040]
    add esp, 4
    cmp ecx, ebx
    jmp near hnf
N446:                                        ; movmp, jpf, add esp, 4
    mov dword [NEXTA], N447
    mov eax, 0x1A0
    mov edx, F447
    mov ecx, 5
    call near pre
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F447: imul ebx, [fs:esi + 0x20]
    inc ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N447:                                        ; movmm, imgp, inc ecx
    BEGIN
    mov dword [NEXTA], N448
    mov eax, 0x19C
    mov edx, F448
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    push eax
    nop
    nop
F448: imul ebx, [0x7F040]
    add esp, 4
    mov ecx, [esi + 0x90]
    jmp near hnf
N448:                                        ; movmu, imf, add esp, 4
    mov dword [NEXTA], N449
    mov eax, 0x19C
    mov edx, F449
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    push eax
    nop
    nop
F449: mov bx, [fs:esi + 0x20]
    pop ecx
    add esp, 4
    jmp near hnf
N449:                                        ; movmu, gp16, pop ecx
    mov dword [NEXTA], N450
    mov eax, 0x1A8
    mov edx, F450
    mov ecx, 7
    call near pre
    nop
    add esp, [esi + 0x17C]
F450: add ebx, [0x7F040]
    ret
    cmp ecx, ebx
    jmp near hnf
N450:                                        ; addm, pfa, ret
    mov dword [NEXTA], N451
    mov eax, 0x1A0
    mov edx, F451
    mov ecx, 5
    call near pre
    nop
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F451: add [0x7F040], ebx
    ret
    pop ecx
    jmp near hnf
N451:                                        ; movmm, rmpf, ret
    mov dword [NEXTA], N452
    mov eax, 0x1A0
    mov edx, F452
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F452: cmp ebx, [fs:esi + 0x24]
    cmp ecx, ebx
    mov [esi + 0x28], ecx
    jmp near hnf
N452:                                        ; movmm, gpa, cmp ecx, ebx
    mov dword [NEXTA], N453
    mov eax, 0x1A8
    mov edx, F453
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
F453: movzx ebx, byte [0x7F041]
    ret
    fchs
    jmp near hnf
N453:                                        ; addm, pfz, ret
    mov dword [NEXTA], N454
    mov eax, 0x1A8
    mov edx, F454
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    add esp, [esi + 0x17C]
F454: mov ebx, [0x7F040]
    nop
    add esp, 4
    jmp near hnf
N454:                                        ; addm, pf, nop
    mov dword [NEXTA], N455
    mov eax, 0x1A0
    mov edx, F455
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
F455: push dword [0x7F040]
    mov ecx, [esi + 0x24]
    cmp ecx, ebx
    jmp near hnf
N455:                                        ; movm, pupf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N456
    mov eax, 0x1A0
    mov edx, F456
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
    nop
F456: mov bx, [fs:esi + 0x20]
    pop ecx
    jmp short N456
    jmp near hnf
N456:                                        ; movmm, gp16, pop ecx
    mov dword [NEXTA], N457
    mov eax, 0x1A0
    mov edx, F457
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F457: jmp dword [0x7F040]
    push ecx
    pop ecx
    jmp near hnf
N457:                                        ; movmm, jpf, push ecx
    mov dword [NEXTA], N458
    mov eax, 0x19C
    mov edx, F458
    mov ecx, 3
    call near pre
    nop
    mov esp, [esi + 0x178]
    push eax
F458: cmp ebx, [fs:esi + 0x24]
    mov ecx, [esi + 0x24]
    nop
    jmp near hnf
N458:                                        ; movmu, gpa, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N459
    mov eax, 0x1A0
    mov edx, F459
    mov ecx, 0
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
F459: imul ebx, [0x7F040]
    mov esp, [esi + 0x17C]
    mov esp, [esi + 0x17C]
    jmp near hnf
N459:                                        ; movm, imf, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N460
    mov eax, 0x1A0
    mov edx, F460
    mov ecx, 7
    call near pre
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F460: imul ebx, [0x7F040]
    mov ecx, [esi + 0x90]
    mov esp, [esi + 0x17C]
    jmp near hnf
N460:                                        ; movmm, imf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N461
    mov eax, 0x1AC
    mov edx, F461
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    sub esp, [esi + 0x174]
F461: imul ebx, [0x7F040]
    mov ecx, [esi + 0x24]
    fchs
    jmp near hnf
N461:                                        ; subm, imf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N462
    mov eax, 0x1A4
    mov edx, F462
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    pop eax
    nop
F462: mov [0x7F040], ebx
    push ecx
    nop
    jmp near hnf
N462:                                        ; movmp, stpf, push ecx
    mov dword [NEXTA], N463
    mov eax, 0x1A4
    mov edx, F463
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    pop eax
F463: fld dword [0x7F040]
    ret
    push ecx
    jmp near hnf
N463:                                        ; movmp, fpf, ret
    mov dword [NEXTA], N464
    mov eax, 0x1A0
    mov edx, F464
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
F464: mov ebx, [0x7F040]
    nop
    ret
    jmp near hnf
N464:                                        ; mov16, pf, nop
    mov dword [NEXTA], N465
    mov eax, 0x1A4
    mov edx, F465
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    pop eax
    nop
F465: pop dword [0x7F040]
    fchs
    fchs
    jmp near hnf
N465:                                        ; movmp, popf, fchs
    mov dword [NEXTA], N466
    mov eax, 0x1A0
    mov edx, F466
    mov ecx, 1
    call near pre
    nop
    mov sp, [esi + 0x178]
F466: mov ebx, [0x7F040]
    mov esp, [esi + 0x17C]
    push ecx
    jmp near hnf
N466:                                        ; mov16, pf, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N467
    mov eax, 0x1A0
    mov edx, F467
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0x30]
    mov sp, [esi + 0x178]
F467: cmp ebx, [fs:esi + 0x24]
    fchs
    add esp, 4
    jmp near hnf
N467:                                        ; mov16, gpa, fchs
    mov dword [NEXTA], N468
    mov eax, 0x1A4
    mov edx, F468
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    pop eax
F468: push dword [0x7F040]
    nop
    push ecx
    jmp near hnf
N468:                                        ; movmp, pupf, nop
    mov dword [NEXTA], N469
    mov eax, 0x19C
    mov edx, F469
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    push eax
F469: fadd dword [fs:esi + 0x20]
    cmp ecx, ebx
    push ecx
    jmp near hnf
N469:                                        ; movmu, fgp, cmp ecx, ebx
    mov dword [NEXTA], N470
    mov eax, 0x19C
    mov edx, F470
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    push eax
F470: movzx ebx, byte [0x7F041]
    jmp short N470
    inc ecx
    jmp near hnf
N470:                                        ; movmu, pfz, jmp short N@
    mov dword [NEXTA], N471
    mov eax, 0x1A8
    mov edx, F471
    mov ecx, 5
    call near pre
    nop
    add esp, [esi + 0x17C]
    nop
F471: fld qword [0x7F040]
    add esp, 4
    ret
    jmp near hnf
N471:                                        ; addm, fqpf, add esp, 4
    mov dword [NEXTA], N472
    mov eax, 0x1A8
    mov edx, F472
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
F472: fadd dword [fs:esi + 0x20]
    mov ecx, [esi + 0x90]
    cmp ecx, ebx
    jmp near hnf
N472:                                        ; addm, fgp, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N473
    mov eax, 0x1A0
    mov edx, F473
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F473: fadd dword [fs:esi + 0x20]
    jmp short N473
    fchs
    jmp near hnf
N473:                                        ; movmm, fgp, jmp short N@
    mov dword [NEXTA], N474
    mov eax, 0x1A0
    mov edx, F474
    mov ecx, 5
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F474: fld dword [0x7F040]
    pop ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N474:                                        ; movmm, fpf, pop ecx
    mov dword [NEXTA], N475
    mov eax, 0x19C
    mov edx, F475
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    push eax
    nop
F475: movzx ebx, byte [0x7F041]
    mov ecx, [esi + 0x24]
    ret
    jmp near hnf
N475:                                        ; movmu, pfz, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N476
    mov eax, 0x19C
    mov edx, F476
    mov ecx, 5
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    push eax
    nop
    nop
F476: imul ebx, [0x7F040]
    pop ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N476:                                        ; movmu, imf, pop ecx
    mov dword [NEXTA], N477
    mov eax, 0x1AC
    mov edx, F477
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    sub esp, [esi + 0x174]
    nop
F477: imul ebx, [0x7F040]
    jmp short N477
    jmp short N477
    jmp near hnf
N477:                                        ; subm, imf, jmp short N@
    mov dword [NEXTA], N478
    mov eax, 0x1A0
    mov edx, F478
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov sp, [esi + 0x178]
    nop
F478: pop dword [0x7F040]
    fchs
    add esp, 4
    jmp near hnf
N478:                                        ; mov16, popf, fchs
    mov dword [NEXTA], N479
    mov eax, 0x1A0
    mov edx, F479
    mov ecx, 2
    call near pre
    mov sp, [esi + 0x178]
    nop
F479: add ebx, [0x7F040]
    mov ecx, [esi + 0x24]
    jmp short N479
    jmp near hnf
N479:                                        ; mov16, pfa, mov ecx, [esi + 0x24]
    BEGIN
    mov dword [NEXTA], N480
    mov eax, 0x1A8
    mov edx, F480
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    add esp, [esi + 0x17C]
F480: mov ebx, [fs:esi + 0x20]
    ret
    pop ecx
    jmp near hnf
N480:                                        ; addm, gp, ret
    mov dword [NEXTA], N481
    mov eax, 0x19C
    mov edx, F481
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    push eax
F481: imul ebx, [fs:esi + 0x20]
    inc ecx
    nop
    jmp near hnf
N481:                                        ; movmu, imgp, inc ecx
    mov dword [NEXTA], N482
    mov eax, 0x1A0
    mov edx, F482
    mov ecx, 3
    call near pre
    nop
    mov esp, [esi + 0x178]
F482: mov [0x7F040], ebx
    mov ecx, [esi + 0x90]
    mov ecx, [esi + 0x90]
    jmp near hnf
N482:                                        ; movm, stpf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N483
    mov eax, 0x1A8
    mov edx, F483
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    add esp, [esi + 0x17C]
F483: mov [0x7F040], ebx
    mov ecx, [esi + 0x24]
    push ecx
    jmp near hnf
N483:                                        ; addm, stpf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N484
    mov eax, 0x1AC
    mov edx, F484
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    sub esp, [esi + 0x174]
    nop
    nop
F484: push dword [0x7F040]
    mov esp, [esi + 0x17C]
    pop ecx
    jmp near hnf
N484:                                        ; subm, pupf, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N485
    mov eax, 0x1A0
    mov edx, F485
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
    nop
F485: mov [0x7F040], ebx
    mov ecx, [esi + 0x24]
    mov ecx, [esi + 0x24]
    jmp near hnf
N485:                                        ; movmm, stpf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N486
    mov eax, 0x19C
    mov edx, F486
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    push eax
    nop
F486: add [0x7F040], ebx
    fchs
    fchs
    jmp near hnf
N486:                                        ; movmu, rmpf, fchs
    mov dword [NEXTA], N487
    mov eax, 0x19C
    mov edx, F487
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    push eax
F487: mov [0x7F040], ebx
    mov ecx, [esi + 0x90]
    push ecx
    jmp near hnf
N487:                                        ; movmu, stpf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N488
    mov eax, 0x1A4
    mov edx, F488
    mov ecx, 3
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    pop eax
    nop
F488: mov ebx, [fs:esi + 0x20]
    cmp ecx, ebx
    mov esp, [esi + 0x17C]
    jmp near hnf
N488:                                        ; movmp, gp, cmp ecx, ebx
    mov dword [NEXTA], N489
    mov eax, 0x1A4
    mov edx, F489
    mov ecx, 6
    call near pre
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F489: pop dword [0x7F040]
    mov ecx, [esi + 0x24]
    mov ecx, [esi + 0x90]
    jmp near hnf
N489:                                        ; movmp, popf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N490
    mov eax, 0x1A0
    mov edx, F490
    mov ecx, 1
    call near pre
    nop
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F490: mov [0x7F040], ebx
    mov ecx, [esi + 0x24]
    pop ecx
    jmp near hnf
N490:                                        ; movmm, stpf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N491
    mov eax, 0x1A0
    mov edx, F491
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov sp, [esi + 0x178]
    nop
    nop
F491: movzx ebx, byte [0x7F041]
    pop ecx
    inc ecx
    jmp near hnf
N491:                                        ; mov16, pfz, pop ecx
    mov dword [NEXTA], N492
    mov eax, 0x1A0
    mov edx, F492
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F492: fadd dword [fs:esi + 0x20]
    mov esp, [esi + 0x17C]
    cmp ecx, ebx
    jmp near hnf
N492:                                        ; movmm, fgp, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N493
    mov eax, 0x1A0
    mov edx, F493
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F493: mov ebx, [0x7EFFE]
    mov [esi + 0x28], ecx
    jmp short N493
    jmp near hnf
N493:                                        ; movmm, pfx, mov [esi + 0x28], ecx
    mov dword [NEXTA], N494
    mov eax, 0x1A0
    mov edx, F494
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    nop
    nop
F494: push dword [0x7F040]
    push ecx
    pop ecx
    jmp near hnf
N494:                                        ; movm, pupf, push ecx
    mov dword [NEXTA], N495
    mov eax, 0x1A0
    mov edx, F495
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
F495: jmp dword [0x7F040]
    mov ecx, [esi + 0x90]
    mov esp, [esi + 0x17C]
    jmp near hnf
N495:                                        ; movm, jpf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N496
    mov eax, 0x1A0
    mov edx, F496
    mov ecx, 0
    call near pre
    push ecx
    pop ecx
    mov sp, [esi + 0x178]
F496: mov bx, [fs:esi + 0x20]
    jmp short N496
    mov [esi + 0x28], ecx
    jmp near hnf
N496:                                        ; mov16, gp16, jmp short N@
    mov dword [NEXTA], N497
    mov eax, 0x1A0
    mov edx, F497
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    nop
F497: fld qword [0x7F040]
    add esp, 4
    inc ecx
    jmp near hnf
N497:                                        ; movm, fqpf, add esp, 4
    mov dword [NEXTA], N498
    mov eax, 0x1A0
    mov edx, F498
    mov ecx, 4
    call near pre
    nop
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F498: fld dword [0x7F040]
    mov esp, [esi + 0x17C]
    jmp short N498
    jmp near hnf
N498:                                        ; movmm, fpf, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N499
    mov eax, 0x1A4
    mov edx, F499
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    pop eax
F499: mov ebx, [0x7EFFE]
    mov esp, [esi + 0x17C]
    fchs
    jmp near hnf
N499:                                        ; movmp, pfx, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N500
    mov eax, 0x1A0
    mov edx, F500
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
F500: imul ebx, [fs:esi + 0x20]
    inc ecx
    fchs
    jmp near hnf
N500:                                        ; mov16, imgp, inc ecx
    mov dword [NEXTA], N501
    mov eax, 0x1A0
    mov edx, F501
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
    nop
    nop
F501: pop dword [0x7F040]
    mov [esi + 0x28], ecx
    mov esp, [esi + 0x17C]
    jmp near hnf
N501:                                        ; mov16, popf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N502
    mov eax, 0x1A8
    mov edx, F502
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0xD0]
    add esp, [esi + 0x17C]
F502: add [fs:esi + 0x20], ebx
    fchs
    mov ecx, [esi + 0x90]
    jmp near hnf
N502:                                        ; addm, rmgp, fchs
    mov dword [NEXTA], N503
    mov eax, 0x1A0
    mov edx, F503
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F503: imul ebx, [fs:esi + 0x20]
    mov ecx, [esi + 0x90]
    fchs
    jmp near hnf
N503:                                        ; movmm, imgp, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N504
    mov eax, 0x1A0
    mov edx, F504
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
F504: push dword [fs:esi + 0x20]
    cmp ecx, ebx
    mov [esi + 0x28], ecx
    jmp near hnf
N504:                                        ; mov16, pugp, cmp ecx, ebx
    mov dword [NEXTA], N505
    mov eax, 0x1A8
    mov edx, F505
    mov ecx, 4
    call near pre
    nop
    add esp, [esi + 0x17C]
    nop
F505: imul ebx, [fs:esi + 0x20]
    jmp short N505
    mov ecx, [esi + 0x90]
    jmp near hnf
N505:                                        ; addm, imgp, jmp short N@
    mov dword [NEXTA], N506
    mov eax, 0x19C
    mov edx, F506
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    push eax
F506: push dword [0x7F040]
    mov ecx, [esi + 0x90]
    pop ecx
    jmp near hnf
N506:                                        ; movmu, pupf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N507
    mov eax, 0x1A0
    mov edx, F507
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F507: pop dword [0x7F040]
    mov esp, [esi + 0x17C]
    mov [esi + 0x28], ecx
    jmp near hnf
N507:                                        ; movmm, popf, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N508
    mov eax, 0x19C
    mov edx, F508
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    push eax
F508: add [fs:esi + 0x20], ebx
    mov ecx, [esi + 0x24]
    ret
    jmp near hnf
N508:                                        ; movmu, rmgp, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N509
    mov eax, 0x1A0
    mov edx, F509
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
    nop
F509: pop dword [0x7F040]
    fchs
    mov ecx, [esi + 0x90]
    jmp near hnf
N509:                                        ; movmm, popf, fchs
    mov dword [NEXTA], N510
    mov eax, 0x1AC
    mov edx, F510
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0xD0]
    sub esp, [esi + 0x174]
F510: jmp dword [0x7F040]
    fchs
    mov ecx, [esi + 0x24]
    jmp near hnf
N510:                                        ; subm, jpf, fchs
    mov dword [NEXTA], N511
    mov eax, 0x1A0
    mov edx, F511
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F511: add ebx, [0x7F040]
    add esp, 4
    mov esp, [esi + 0x17C]
    jmp near hnf
N511:                                        ; movm, pfa, add esp, 4
    BEGIN
    mov dword [NEXTA], N512
    mov eax, 0x1A0
    mov edx, F512
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    nop
    nop
F512: xchg ebx, [0x7F040]
    mov esp, [esi + 0x17C]
    ret
    jmp near hnf
N512:                                        ; movm, xpf, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N513
    mov eax, 0x1A0
    mov edx, F513
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
F513: fld dword [0x7F040]
    inc ecx
    add esp, 4
    jmp near hnf
N513:                                        ; movm, fpf, inc ecx
    mov dword [NEXTA], N514
    mov eax, 0x1A0
    mov edx, F514
    mov ecx, 2
    call near pre
    mov esp, [esi + 0x178]
    nop
F514: push dword [fs:esi + 0x20]
    mov [esi + 0x28], ecx
    push ecx
    jmp near hnf
N514:                                        ; movm, pugp, mov [esi + 0x28], ecx
    mov dword [NEXTA], N515
    mov eax, 0x1A0
    mov edx, F515
    mov ecx, 1
    call near pre
    nop
    mov esp, [esi + 0x178]
F515: fld qword [0x7F040]
    mov [esi + 0x28], ecx
    mov esp, [esi + 0x17C]
    jmp near hnf
N515:                                        ; movm, fqpf, mov [esi + 0x28], ecx
    mov dword [NEXTA], N516
    mov eax, 0x1A0
    mov edx, F516
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    nop
F516: pop dword [0x7F040]
    fchs
    mov ecx, [esi + 0x90]
    jmp near hnf
N516:                                        ; movm, popf, fchs
    mov dword [NEXTA], N517
    mov eax, 0x1A0
    mov edx, F517
    mov ecx, 4
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    nop
F517: imul ebx, [fs:esi + 0x20]
    inc ecx
    jmp short N517
    jmp near hnf
N517:                                        ; movm, imgp, inc ecx
    mov dword [NEXTA], N518
    mov eax, 0x1A0
    mov edx, F518
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
F518: xchg ebx, [0x7F040]
    pop ecx
    mov ecx, [esi + 0x24]
    jmp near hnf
N518:                                        ; mov16, xpf, pop ecx
    mov dword [NEXTA], N519
    mov eax, 0x19C
    mov edx, F519
    mov ecx, 6
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    push eax
    nop
F519: push dword [0x7F040]
    cmp ecx, ebx
    mov ecx, [esi + 0x90]
    jmp near hnf
N519:                                        ; movmu, pupf, cmp ecx, ebx
    mov dword [NEXTA], N520
    mov eax, 0x1A0
    mov edx, F520
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F520: fld qword [0x7F040]
    jmp short N520
    mov ecx, [esi + 0x24]
    jmp near hnf
N520:                                        ; movm, fqpf, jmp short N@
    mov dword [NEXTA], N521
    mov eax, 0x19C
    mov edx, F521
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    push eax
    nop
F521: push dword [fs:esi + 0x20]
    inc ecx
    add esp, 4
    jmp near hnf
N521:                                        ; movmu, pugp, inc ecx
    mov dword [NEXTA], N522
    mov eax, 0x1A0
    mov edx, F522
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
F522: mov bx, [fs:esi + 0x20]
    fchs
    add esp, 4
    jmp near hnf
N522:                                        ; movm, gp16, fchs
    mov dword [NEXTA], N523
    mov eax, 0x1A0
    mov edx, F523
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
F523: fld qword [0x7F040]
    mov ecx, [esi + 0x24]
    fchs
    jmp near hnf
N523:                                        ; movm, fqpf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N524
    mov eax, 0x1A0
    mov edx, F524
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
    nop
F524: mov ebx, [0x7F040]
    fchs
    fchs
    jmp near hnf
N524:                                        ; mov16, pf, fchs
    mov dword [NEXTA], N525
    mov eax, 0x1A0
    mov edx, F525
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    nop
    nop
F525: push dword [0x7F040]
    add esp, 4
    pop ecx
    jmp near hnf
N525:                                        ; movm, pupf, add esp, 4
    mov dword [NEXTA], N526
    mov eax, 0x1AC
    mov edx, F526
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    sub esp, [esi + 0x174]
F526: movzx ebx, byte [0x7F041]
    ret
    mov [esi + 0x28], ecx
    jmp near hnf
N526:                                        ; subm, pfz, ret
    mov dword [NEXTA], N527
    mov eax, 0x1A0
    mov edx, F527
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    nop
    nop
F527: cmp ebx, [fs:esi + 0x24]
    push ecx
    jmp short N527
    jmp near hnf
N527:                                        ; movm, gpa, push ecx
    mov dword [NEXTA], N528
    mov eax, 0x1A0
    mov edx, F528
    mov ecx, 0
    call near pre
    nop
    mov esp, [esi + 0x178]
    nop
F528: imul ebx, [fs:esi + 0x20]
    nop
    mov ecx, [esi + 0x90]
    jmp near hnf
N528:                                        ; movm, imgp, nop
    mov dword [NEXTA], N529
    mov eax, 0x1A8
    mov edx, F529
    mov ecx, 4
    call near pre
    add esp, [esi + 0x17C]
F529: fld dword [0x7F040]
    mov ecx, [esi + 0x90]
    jmp short N529
    jmp near hnf
N529:                                        ; addm, fpf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N530
    mov eax, 0x1AC
    mov edx, F530
    mov ecx, 3
    call near pre
    push ecx
    pop ecx
    sub esp, [esi + 0x174]
    nop
    nop
F530: imul ebx, [0x7F040]
    mov ecx, [esi + 0x24]
    mov ecx, [esi + 0x24]
    jmp near hnf
N530:                                        ; subm, imf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N531
    mov eax, 0x1A8
    mov edx, F531
    mov ecx, 3
    call near pre
    push ecx
    pop ecx
    add esp, [esi + 0x17C]
F531: add [fs:esi + 0x20], ebx
    mov ecx, [esi + 0x24]
    inc ecx
    jmp near hnf
N531:                                        ; addm, rmgp, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N532
    mov eax, 0x1A8
    mov edx, F532
    mov ecx, 5
    call near pre
    nop
    add esp, [esi + 0x17C]
    nop
F532: movzx ebx, byte [0x7F041]
    mov ecx, [esi + 0x24]
    mov esp, [esi + 0x17C]
    jmp near hnf
N532:                                        ; addm, pfz, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N533
    mov eax, 0x1AC
    mov edx, F533
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    sub esp, [esi + 0x174]
F533: imul ebx, [0x7F040]
    ret
    add esp, 4
    jmp near hnf
N533:                                        ; subm, imf, ret
    mov dword [NEXTA], N534
    mov eax, 0x1AC
    mov edx, F534
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    sub esp, [esi + 0x174]
F534: push dword [0x7F040]
    push ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N534:                                        ; subm, pupf, push ecx
    mov dword [NEXTA], N535
    mov eax, 0x1A0
    mov edx, F535
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
    nop
F535: add ebx, [0x7F040]
    mov ecx, [esi + 0x24]
    mov esp, [esi + 0x17C]
    jmp near hnf
N535:                                        ; mov16, pfa, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N536
    mov eax, 0x1A8
    mov edx, F536
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
    nop
F536: add [fs:esi + 0x20], ebx
    pop ecx
    push ecx
    jmp near hnf
N536:                                        ; addm, rmgp, pop ecx
    mov dword [NEXTA], N537
    mov eax, 0x1A0
    mov edx, F537
    mov ecx, 3
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F537: fadd dword [fs:esi + 0x20]
    mov [esi + 0x28], ecx
    add esp, 4
    jmp near hnf
N537:                                        ; movmm, fgp, mov [esi + 0x28], ecx
    mov dword [NEXTA], N538
    mov eax, 0x1A0
    mov edx, F538
    mov ecx, 2
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F538: imul ebx, [fs:esi + 0x20]
    mov ecx, [esi + 0x90]
    mov ecx, [esi + 0x24]
    jmp near hnf
N538:                                        ; movmm, imgp, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N539
    mov eax, 0x19C
    mov edx, F539
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    push eax
    nop
    nop
F539: mov ebx, [0x7F040]
    mov ecx, [esi + 0x24]
    fchs
    jmp near hnf
N539:                                        ; movmu, pf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N540
    mov eax, 0x1A0
    mov edx, F540
    mov ecx, 2
    call near pre
    push ecx
    pop ecx
    mov sp, [esi + 0x178]
F540: add ebx, [0x7F040]
    ret
    mov [esi + 0x28], ecx
    jmp near hnf
N540:                                        ; mov16, pfa, ret
    mov dword [NEXTA], N541
    mov eax, 0x1AC
    mov edx, F541
    mov ecx, 7
    call near pre
    nop
    sub esp, [esi + 0x174]
F541: movzx ebx, byte [0x7F041]
    fchs
    push ecx
    jmp near hnf
N541:                                        ; subm, pfz, fchs
    mov dword [NEXTA], N542
    mov eax, 0x1A0
    mov edx, F542
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    nop
F542: movzx ebx, byte [0x7F041]
    fchs
    mov ecx, [esi + 0x24]
    jmp near hnf
N542:                                        ; movm, pfz, fchs
    mov dword [NEXTA], N543
    mov eax, 0x1A0
    mov edx, F543
    mov ecx, 1
    call near pre
    nop
    mov esp, [esi + 0x178]
F543: cmp ebx, [fs:esi + 0x24]
    pop ecx
    add esp, 4
    jmp near hnf
N543:                                        ; movm, gpa, pop ecx
    BEGIN
    mov dword [NEXTA], N544
    mov eax, 0x1A0
    mov edx, F544
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F544: add [0x7F040], ebx
    push ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N544:                                        ; movmm, rmpf, push ecx
    mov dword [NEXTA], N545
    mov eax, 0x1AC
    mov edx, F545
    mov ecx, 1
    call near pre
    sub esp, [esi + 0x174]
F545: cmp ebx, [fs:esi + 0x24]
    push ecx
    ret
    jmp near hnf
N545:                                        ; subm, gpa, push ecx
    mov dword [NEXTA], N546
    mov eax, 0x19C
    mov edx, F546
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    push eax
    nop
    nop
F546: mov ebx, [0x7EFFE]
    inc ecx
    jmp short N546
    jmp near hnf
N546:                                        ; movmu, pfx, inc ecx
    mov dword [NEXTA], N547
    mov eax, 0x1A8
    mov edx, F547
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    add esp, [esi + 0x17C]
F547: movzx ebx, byte [0x7F041]
    mov [esi + 0x28], ecx
    cmp ecx, ebx
    jmp near hnf
N547:                                        ; addm, pfz, mov [esi + 0x28], ecx
    mov dword [NEXTA], N548
    mov eax, 0x1A8
    mov edx, F548
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    add esp, [esi + 0x17C]
F548: fld dword [0x7F040]
    pop ecx
    nop
    jmp near hnf
N548:                                        ; addm, fpf, pop ecx
    mov dword [NEXTA], N549
    mov eax, 0x1A4
    mov edx, F549
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F549: push dword [fs:esi + 0x20]
    inc ecx
    jmp short N549
    jmp near hnf
N549:                                        ; movmp, pugp, inc ecx
    mov dword [NEXTA], N550
    mov eax, 0x1A4
    mov edx, F550
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F550: xchg ebx, [0x7F040]
    ret
    jmp short N550
    jmp near hnf
N550:                                        ; movmp, xpf, ret
    mov dword [NEXTA], N551
    mov eax, 0x1A0
    mov edx, F551
    mov ecx, 0
    call near pre
    push ecx
    pop ecx
    mov sp, [esi + 0x178]
    nop
    nop
F551: imul ebx, [fs:esi + 0x20]
    mov ecx, [esi + 0x90]
    fchs
    jmp near hnf
N551:                                        ; mov16, imgp, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N552
    mov eax, 0x1A0
    mov edx, F552
    mov ecx, 5
    call near pre
    push ecx
    pop ecx
    mov sp, [esi + 0x178]
    nop
F552: cmp ebx, [fs:esi + 0x24]
    push ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N552:                                        ; mov16, gpa, push ecx
    mov dword [NEXTA], N553
    mov eax, 0x1A0
    mov edx, F553
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F553: fld qword [0x7F040]
    mov ecx, [esi + 0x90]
    nop
    jmp near hnf
N553:                                        ; movmm, fqpf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N554
    mov eax, 0x1A4
    mov edx, F554
    mov ecx, 5
    call near pre
    nop
    mov esp, [esi + 0x178]
    pop eax
    nop
    nop
F554: push dword [fs:esi + 0x20]
    mov ecx, [esi + 0x90]
    mov esp, [esi + 0x17C]
    jmp near hnf
N554:                                        ; movmp, pugp, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N555
    mov eax, 0x1A0
    mov edx, F555
    mov ecx, 4
    call near pre
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
    nop
F555: cmp ebx, [fs:esi + 0x24]
    mov ecx, [esi + 0x24]
    cmp ecx, ebx
    jmp near hnf
N555:                                        ; movmm, gpa, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N556
    mov eax, 0x1A0
    mov edx, F556
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
F556: fld dword [0x7F040]
    cmp ecx, ebx
    fchs
    jmp near hnf
N556:                                        ; movm, fpf, cmp ecx, ebx
    mov dword [NEXTA], N557
    mov eax, 0x1A8
    mov edx, F557
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
F557: mov ebx, [0x7F040]
    fchs
    fchs
    jmp near hnf
N557:                                        ; addm, pf, fchs
    mov dword [NEXTA], N558
    mov eax, 0x1A4
    mov edx, F558
    mov ecx, 0
    call near pre
    mov esp, [esi + 0x178]
    pop eax
F558: push dword [fs:esi + 0x20]
    pop ecx
    fchs
    jmp near hnf
N558:                                        ; movmp, pugp, pop ecx
    mov dword [NEXTA], N559
    mov eax, 0x1A0
    mov edx, F559
    mov ecx, 0
    call near pre
    push ecx
    pop ecx
    mov sp, [esi + 0x178]
F559: add [fs:esi + 0x20], ebx
    push ecx
    ret
    jmp near hnf
N559:                                        ; mov16, rmgp, push ecx
    mov dword [NEXTA], N560
    mov eax, 0x1A0
    mov edx, F560
    mov ecx, 3
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
F560: push dword [fs:esi + 0x20]
    fchs
    cmp ecx, ebx
    jmp near hnf
N560:                                        ; movm, pugp, fchs
    mov dword [NEXTA], N561
    mov eax, 0x1A0
    mov edx, F561
    mov ecx, 2
    call near pre
    mov sp, [esi + 0x178]
F561: mov bx, [fs:esi + 0x20]
    jmp short N561
    jmp short N561
    jmp near hnf
N561:                                        ; mov16, gp16, jmp short N@
    mov dword [NEXTA], N562
    mov eax, 0x1A0
    mov edx, F562
    mov ecx, 2
    call near pre
    mov esp, [esi + 0x178]
    nop
F562: mov ebx, [0x7F040]
    cmp ecx, ebx
    mov esp, [esi + 0x17C]
    jmp near hnf
N562:                                        ; movm, pf, cmp ecx, ebx
    mov dword [NEXTA], N563
    mov eax, 0x1A0
    mov edx, F563
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F563: add [0x7F040], ebx
    inc ecx
    pop ecx
    jmp near hnf
N563:                                        ; movmm, rmpf, inc ecx
    mov dword [NEXTA], N564
    mov eax, 0x1A4
    mov edx, F564
    mov ecx, 4
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    pop eax
F564: mov [fs:esi + 0x20], ebx
    fchs
    ret
    jmp near hnf
N564:                                        ; movmp, stgp, fchs
    mov dword [NEXTA], N565
    mov eax, 0x1A4
    mov edx, F565
    mov ecx, 4
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    pop eax
    nop
F565: cmp ebx, [fs:esi + 0x24]
    fchs
    pop ecx
    jmp near hnf
N565:                                        ; movmp, gpa, fchs
    mov dword [NEXTA], N566
    mov eax, 0x1A8
    mov edx, F566
    mov ecx, 0
    call near pre
    push ecx
    pop ecx
    add esp, [esi + 0x17C]
    nop
    nop
F566: mov [fs:esi + 0x20], ebx
    cmp ecx, ebx
    ret
    jmp near hnf
N566:                                        ; addm, stgp, cmp ecx, ebx
    mov dword [NEXTA], N567
    mov eax, 0x1A8
    mov edx, F567
    mov ecx, 2
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
    nop
    nop
F567: mov [fs:esi + 0x20], ebx
    pop ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N567:                                        ; addm, stgp, pop ecx
    mov dword [NEXTA], N568
    mov eax, 0x1A0
    mov edx, F568
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
    nop
F568: xchg ebx, [0x7F040]
    ret
    mov ecx, [esi + 0x24]
    jmp near hnf
N568:                                        ; movmm, xpf, ret
    mov dword [NEXTA], N569
    mov eax, 0x1AC
    mov edx, F569
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    sub esp, [esi + 0x174]
    nop
F569: imul ebx, [0x7F040]
    pop ecx
    jmp short N569
    jmp near hnf
N569:                                        ; subm, imf, pop ecx
    mov dword [NEXTA], N570
    mov eax, 0x1AC
    mov edx, F570
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0x30]
    sub esp, [esi + 0x174]
    nop
    nop
F570: jmp dword [0x7F040]
    mov ecx, [esi + 0x24]
    ret
    jmp near hnf
N570:                                        ; subm, jpf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N571
    mov eax, 0x1A8
    mov edx, F571
    mov ecx, 5
    call near pre
    add esp, [esi + 0x17C]
F571: push dword [0x7F040]
    mov ecx, [esi + 0x90]
    add esp, 4
    jmp near hnf
N571:                                        ; addm, pupf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N572
    mov eax, 0x1A0
    mov edx, F572
    mov ecx, 7
    call near pre
    mov sp, [esi + 0x178]
    nop
    nop
F572: push dword [0x7F040]
    cmp ecx, ebx
    mov esp, [esi + 0x17C]
    jmp near hnf
N572:                                        ; mov16, pupf, cmp ecx, ebx
    mov dword [NEXTA], N573
    mov eax, 0x1A0
    mov edx, F573
    mov ecx, 7
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F573: add ebx, [0x7F040]
    cmp ecx, ebx
    ret
    jmp near hnf
N573:                                        ; movmm, pfa, cmp ecx, ebx
    mov dword [NEXTA], N574
    mov eax, 0x19C
    mov edx, F574
    mov ecx, 2
    call near pre
    push ecx
    pop ecx
    mov esp, [esi + 0x178]
    push eax
    nop
F574: add [fs:esi + 0x20], ebx
    push ecx
    mov [esi + 0x28], ecx
    jmp near hnf
N574:                                        ; movmu, rmgp, push ecx
    mov dword [NEXTA], N575
    mov eax, 0x1A8
    mov edx, F575
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
    nop
    nop
F575: xchg ebx, [0x7F040]
    add esp, 4
    inc ecx
    jmp near hnf
N575:                                        ; addm, xpf, add esp, 4
    BEGIN
    mov dword [NEXTA], N576
    mov eax, 0x1A0
    mov edx, F576
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov sp, [esi + 0x178]
    nop
F576: mov [fs:esi + 0x20], ebx
    mov ecx, [esi + 0x90]
    push ecx
    jmp near hnf
N576:                                        ; mov16, stgp, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N577
    mov eax, 0x1A4
    mov edx, F577
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    pop eax
F577: mov ebx, [0x7F040]
    fchs
    ret
    jmp near hnf
N577:                                        ; movmp, pf, fchs
    mov dword [NEXTA], N578
    mov eax, 0x1A0
    mov edx, F578
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    nop
    nop
F578: add ebx, [0x7F040]
    pop ecx
    nop
    jmp near hnf
N578:                                        ; movm, pfa, pop ecx
    mov dword [NEXTA], N579
    mov eax, 0x1A0
    mov edx, F579
    mov ecx, 5
    call near pre
    mov [esi + 0x44], ecx
    mov esp, [esi + 0x178]
F579: mov [0x7F040], ebx
    fchs
    fchs
    jmp near hnf
N579:                                        ; movm, stpf, fchs
    mov dword [NEXTA], N580
    mov eax, 0x1A8
    mov edx, F580
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0x30]
    add esp, [esi + 0x17C]
    nop
    nop
F580: xchg ebx, [0x7F040]
    nop
    mov esp, [esi + 0x17C]
    jmp near hnf
N580:                                        ; addm, xpf, nop
    mov dword [NEXTA], N581
    mov eax, 0x1A8
    mov edx, F581
    mov ecx, 3
    call near pre
    nop
    add esp, [esi + 0x17C]
F581: mov ebx, [0x7F040]
    mov ecx, [esi + 0x24]
    pop ecx
    jmp near hnf
N581:                                        ; addm, pf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N582
    mov eax, 0x1A8
    mov edx, F582
    mov ecx, 7
    call near pre
    mov ecx, [esi + 0x30]
    add esp, [esi + 0x17C]
F582: imul ebx, [0x7F040]
    ret
    jmp short N582
    jmp near hnf
N582:                                        ; addm, imf, ret
    mov dword [NEXTA], N583
    mov eax, 0x1A8
    mov edx, F583
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0xD0]
    mov eax, [esi + 0x34]
    add esp, [esi + 0x17C]
F583: mov ebx, [0x7F040]
    nop
    pop ecx
    jmp near hnf
N583:                                        ; addm, pf, nop
    mov dword [NEXTA], N584
    mov eax, 0x1A4
    mov edx, F584
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
    pop eax
    nop
F584: imul ebx, [0x7F040]
    add esp, 4
    add esp, 4
    jmp near hnf
N584:                                        ; movmp, imf, add esp, 4
    mov dword [NEXTA], N585
    mov eax, 0x1A0
    mov edx, F585
    mov ecx, 1
    call near pre
    mov ecx, [esi + 0xD0]
    mov esp, [esi + 0x178]
    nop
    nop
F585: mov [0x7F040], ebx
    mov ecx, [esi + 0x90]
    mov esp, [esi + 0x17C]
    jmp near hnf
N585:                                        ; movm, stpf, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N586
    mov eax, 0x1A8
    mov edx, F586
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    add esp, [esi + 0x17C]
    nop
    nop
F586: fld dword [0x7F040]
    jmp short N586
    push ecx
    jmp near hnf
N586:                                        ; addm, fpf, jmp short N@
    mov dword [NEXTA], N587
    mov eax, 0x1A0
    mov edx, F587
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    mov sp, [esi + 0x178]
F587: add ebx, [0x7F040]
    push ecx
    pop ecx
    jmp near hnf
N587:                                        ; mov16, pfa, push ecx
    mov dword [NEXTA], N588
    mov eax, 0x1A0
    mov edx, F588
    mov ecx, 3
    call near pre
    mov [esi + 0x44], ecx
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F588: imul ebx, [0x7F040]
    inc ecx
    push ecx
    jmp near hnf
N588:                                        ; movmm, imf, inc ecx
    mov dword [NEXTA], N589
    mov eax, 0x1A8
    mov edx, F589
    mov ecx, 1
    call near pre
    mov [esi + 0x44], ecx
    add esp, [esi + 0x17C]
    nop
F589: cmp ebx, [fs:esi + 0x24]
    add esp, 4
    jmp short N589
    jmp near hnf
N589:                                        ; addm, gpa, add esp, 4
    mov dword [NEXTA], N590
    mov eax, 0x1A8
    mov edx, F590
    mov ecx, 3
    call near pre
    mov ecx, [esi + 0xD0]
    add esp, [esi + 0x17C]
F590: add [0x7F040], ebx
    push ecx
    ret
    jmp near hnf
N590:                                        ; addm, rmpf, push ecx
    mov dword [NEXTA], N591
    mov eax, 0x1A8
    mov edx, F591
    mov ecx, 6
    call near pre
    mov ecx, [esi + 0xD0]
    add esp, [esi + 0x17C]
    nop
    nop
F591: xchg ebx, [0x7F040]
    ret
    nop
    jmp near hnf
N591:                                        ; addm, xpf, ret
    mov dword [NEXTA], N592
    mov eax, 0x1AC
    mov edx, F592
    mov ecx, 2
    call near pre
    sub esp, [esi + 0x174]
F592: mov [fs:esi + 0x20], ebx
    push ecx
    jmp short N592
    jmp near hnf
N592:                                        ; subm, stgp, push ecx
    mov dword [NEXTA], N593
    mov eax, 0x1A8
    mov edx, F593
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0x30]
    add esp, [esi + 0x17C]
F593: add [fs:esi + 0x20], ebx
    mov ecx, [esi + 0x90]
    mov [esi + 0x28], ecx
    jmp near hnf
N593:                                        ; addm, rmgp, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N594
    mov eax, 0x1A0
    mov edx, F594
    mov ecx, 0
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    mov esp, [esi + 0x178]
F594: mov ebx, [0x7EFFE]
    mov ecx, [esi + 0x90]
    mov [esi + 0x28], ecx
    jmp near hnf
N594:                                        ; movm, pfx, mov ecx, [esi + 0x90]
    mov dword [NEXTA], N595
    mov eax, 0x1A0
    mov edx, F595
    mov ecx, 0
    call near pre
    mov ecx, [esi + 0x30]
    mov eax, [esi + 0x34]
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
F595: movzx ebx, byte [0x7F041]
    pop ecx
    mov ecx, [esi + 0x90]
    jmp near hnf
N595:                                        ; movmm, pfz, pop ecx
    mov dword [NEXTA], N596
    mov eax, 0x1A0
    mov edx, F596
    mov ecx, 7
    call near pre
    mov [esi + 0x44], ecx
    mov sp, [esi + 0x178]
    nop
F596: add [0x7F040], ebx
    mov ecx, [esi + 0x24]
    jmp short N596
    jmp near hnf
N596:                                        ; mov16, rmpf, mov ecx, [esi + 0x24]
    mov dword [NEXTA], N597
    mov eax, 0x19C
    mov edx, F597
    mov ecx, 5
    call near pre
    mov ecx, [esi + 0x30]
    mov esp, [esi + 0x178]
    push eax
    nop
    nop
F597: mov bx, [fs:esi + 0x20]
    mov esp, [esi + 0x17C]
    cmp ecx, ebx
    jmp near hnf
N597:                                        ; movmu, gp16, mov esp, [esi + 0x17C]
    mov dword [NEXTA], N598
    mov eax, 0x1A0
    mov edx, F598
    mov ecx, 1
    call near pre
    mov esp, [esi + 0x178]
    mov eax, [esi + 0x20]
    nop
F598: mov [0x7F040], ebx
    jmp short N598
    pop ecx
    jmp near hnf
N598:                                        ; movmm, stpf, jmp short N@
    mov dword [NEXTA], N599
    mov eax, 0x1A8
    mov edx, F599
    mov ecx, 6
    call near pre
    mov [esi + 0x44], ecx
    mov eax, [esi + 0x100]
    add esp, [esi + 0x17C]
F599: pop dword [0x7F040]
    mov esp, [esi + 0x17C]
    ret
    jmp near hnf
N599:                                        ; addm, popf, mov esp, [esi + 0x17C]
    mov esp, KSTK
    cli
    mov eax, [CASEN]
    out DATA_PORT, eax
    mov eax, [BADS]
    out DATA_PORT, eax

    mov al, 1
    out STATUS_PORT, al
    hlt
