; p2i_dpfirst: 195 instructions as the last one of their page, the data's page and the next code page absent or not, 1 of 4: no store is lost
; (dpfirst). The words demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in cases 75 7f 89 c0 c1 c2 c3 c5 12e 130 133 156 158
; 15b 1e2 1e4 1e6 1e7 1e8 1e9 (hexadecimal): flags and results that Intel leaves undefined, the write bit of a read-modify-write's page fault, and CR2
; of a frame or a descriptor, which a 486 may give otherwise.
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
    jmp strict near lv_go
V     equ 0x23000
VBACK equ V
VCNT  equ V + 4
VMSK  equ V + 8
VFL   equ V + 12
VX    equ V + 16
VS    equ V + 20
VCASE equ V + 24
VA    equ V + 28
VEFL  equ V + 32
VSEL  equ V + 36
VLEN  equ V + 40
G2    equ 0x24000
I2    equ 0x26000
TS    equ 0x27000
DP    equ 0x50000
DP2   equ 0x51000
FEND  equ 0x41000
MODE  equ 0
%macro STUB 2
hv%1:
%if %2 == 0
    push dword 0
%endif
    push dword %1
    jmp strict near ev
%endmacro
    STUB 0, 0
    STUB 1, 0
    STUB 3, 0
    STUB 4, 0
    STUB 5, 0
    STUB 6, 0
    STUB 7, 0
    STUB 8, 1
    STUB 10, 1
    STUB 11, 1
    STUB 12, 1
    STUB 13, 1
    STUB 14, 1
    STUB 16, 0
    STUB 17, 1
    STUB 0x49, 0
irq:
    push eax
    in al, 0x20
    pop eax
    iretd

ev:                                  ; EDI ESI EBP ESP EBX EDX ECX EAX, vector, error code, EIP, CS, EFLAGS, ESP, SS
    pushad
    mov ebp, esp
    push ds
    push es
    mov eax, 0x10
    mov ds, ax
    mov es, ax
    cld
    cmp dword [ebp + 32], 0x49
    je near done
    mov eax, [ebp + 32]
    shl eax, 16
    mov ax, [ebp + 36]
    or eax, 0xE0000000
    test dword [VFL], 8
    jz .nw
    and eax, ~2
.nw: out DATA_PORT, eax
    mov eax, [ebp + 40]
    out DATA_PORT, eax
    cmp dword [ebp + 32], 14
    jne .n14
    mov eax, cr2
    out DATA_PORT, eax
.n14:
    cmp dword [ebp + 32], 1
    jne .n1
    mov eax, dr6
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
.n1:
%assign K 0
%rep 8
 %if K != 3
    mov eax, [ebp + K * 4]
    out DATA_PORT, eax
 %endif
 %assign K K + 1
%endrep
    mov eax, [ebp + 48]
    and eax, [VMSK]
    out DATA_PORT, eax
    mov eax, [ebp + 52]
    out DATA_PORT, eax
    mov eax, [ebp - 4]
    shl eax, 16
    mov ax, [ebp - 8]
    out DATA_PORT, eax
    dec dword [VCNT]
    js near stop
    cmp dword [ebp + 32], 14
    je .pf
    cmp dword [ebp + 32], 1
    je .ret
    mov dword [ebp + 40], FEND       ; go on behind it
    jmp short .ret
.pf:
    mov eax, cr2
    mov ecx, eax
    shr ecx, 12
    mov edx, ecx
    shl edx, 12
    or edx, 0x67
    mov [PTAB + ecx * 4], edx
    invlpg [eax]
.ret:
    pop es
    pop ds
    popad
    add esp, 8
    iretd
stop:
    OUTR 0xDEAD0001
    jmp short done2
done:
    OUTR 0xD0000000
    and dword [ebp + 48], ~0x10000
%assign K 0
%rep 8
 %if K != 3
    mov eax, [ebp + K * 4]
    out DATA_PORT, eax
 %endif
 %assign K K + 1
%endrep
    mov eax, [ebp + 48]
    and eax, [VMSK]
    out DATA_PORT, eax
    mov eax, [ebp + 52]
    out DATA_PORT, eax
    mov eax, [ebp - 4]
    shl eax, 16
    mov ax, [ebp - 8]
    out DATA_PORT, eax
done2:
    xor eax, eax
    mov dr7, eax
    mov ax, gs
    shl eax, 16
    mov ax, fs
    out DATA_PORT, eax
    xor eax, eax
    mov fs, ax
    mov gs, ax
    mov dword [PTAB + 0x50 * 4], DP | 7
    mov dword [PTAB + 0x51 * 4], DP2 | 7
    mov eax, cr3
    mov cr3, eax
    test dword [VFL], 2
    jz .nofp
    fnstenv [0x23800]
    mov eax, [0x23800]
    shl eax, 16
    mov ax, [0x23804]
    out DATA_PORT, eax
    movzx eax, word [0x23808]
    out DATA_PORT, eax
.nofp:
    fninit
    test dword [VFL], 4
    jnz .nomem
    xor eax, eax
    mov esi, DP + 0xE0
    mov ecx, 24
    call hash
    mov esi, DP + 0xFC0
    mov ecx, 36
    call hash
    out DATA_PORT, eax
.nomem:
    jmp near next
hash:
    rol eax, 5
    xor eax, [esi]
    add esi, 4
    dec ecx
    jnz hash
    ret
lv_go:
    mov esi, CODE_BASE + lv_gdt
    mov edi, G2
    mov ecx, (lv_gdte - lv_gdt) / 4
    rep movsd
    lgdt [cs:lv_gd]
    mov edi, TS
    mov ecx, 0x68 / 4 + 1
    xor eax, eax
    rep stosd
    mov dword [TS + 4], 0x38000
    mov dword [TS + 8], 0x10
    mov word [TS + 0x66], 0x68
    mov ax, 0x18
    ltr ax
    mov edi, I2
    mov ecx, 0x4A * 2
    xor eax, eax
    rep stosd
%macro G3 2
    mov dword [I2 + %1 * 8], 0x00080000 + (%2 - $$)
    mov dword [I2 + %1 * 8 + 4], 0x0000EE00
%endmacro
%macro G0 2
    mov dword [I2 + %1 * 8], 0x00080000 + (%2 - $$)
    mov dword [I2 + %1 * 8 + 4], 0x00008E00
%endmacro
    G0 0, hv0
    G0 1, hv1
    G3 3, hv3
    G3 4, hv4
    G3 5, hv5
    G0 6, hv6
    G0 7, hv7
    G0 8, hv8
    G0 10, hv10
    G0 11, hv11
    G0 12, hv12
    G0 13, hv13
    G0 14, hv14
    G0 16, hv16
    G0 17, hv17
    G0 0x20, irq
    G3 0x49, hv0x49
    mov dword [I2 + 0x41 * 8], 0x00080000 ; not present
    mov dword [I2 + 0x41 * 8 + 4], 0x00006E00
    mov dword [I2 + 0x42 * 8], 0x00080000 ; level 0 only
    mov dword [I2 + 0x42 * 8 + 4], 0x00008E00
    mov dword [I2 + 0x43 * 8], 0x07F80000 ; a selector beyond the GDT
    mov dword [I2 + 0x43 * 8 + 4], 0x0000EE00
    lidt [cs:lv_id]
    mov eax, cr0
    or eax, 0x10020 | ((MODE & 4) << 16) ; WP, NE, AM
    and eax, ~0xE
    mov cr0, eax
    mov dword [0x23A00], 0x5A5A1234
    mov dword [0x23A08], 0x2B
    mov dword [0x23A0C], 0x37B           ; the x87's control word: division by zero not masked
    mov dword [FEND], 0x000049CD         ; INT 49h
    mov dword [VCASE], 0
    mov dword [VX], 0
nextx:
    mov dword [VS], 0
nexts:
    mov dword [VBACK], next
    inc dword [VCASE]
    mov eax, [VCASE]
    or eax, 0xCA000000
    out DATA_PORT, eax
    mov esp, 0x38000
    ; the data as at the beginning
    mov eax, 0x3F800001
    mov edi, DP + 0xE0
    mov ecx, 24
.f1: mov [edi], eax
    inc eax
    add edi, 4
    dec ecx
    jnz .f1
    mov edi, DP + 0xFC0
    mov ecx, 36
.f2: mov [edi], eax
    inc eax
    add edi, 4
    dec ecx
    jnz .f2
    mov ebx, [VX]
    imul ebx, ebx, 24
    add ebx, CODE_BASE + xtab
    mov eax, [ebx + 12]
    mov [VMSK], eax
    mov eax, [ebx + 16]
    mov [VFL], eax
    mov dword [VCNT], 12
    ; the state
    mov ebp, [VS]
    mov ebp, [CODE_BASE + slist + ebp * 4]
    shl ebp, 4
    add ebp, CODE_BASE + stab
    mov eax, [ebp + 8]
    mov [VA], eax
    mov eax, [ebp + 12]
    mov [VSEL], eax
    test dword [ebx + 16], 1
    jz .noi
    mov edi, [VA]
    mov dword [edi], FEND
    mov dword [edi + 4], 0x23
    mov dword [edi + 8], 0x246
.noi:
    ; the fragment: a common beginning (by the case's number), the instruction's own, the instruction
    mov ecx, [ebx + 4]
    mov edi, FEND
    sub edi, ecx
    mov edx, edi
    mov esi, [ebx]
    rep movsb
    mov eax, [VCASE]
    xor ecx, ecx
    push edx
    xor edx, edx
    mov ecx, 3
    div ecx
    mov eax, edx
    pop edx
    mov ecx, [CODE_BASE + ptab + eax * 8 + 4]
    mov esi, [CODE_BASE + ptab + eax * 8]
    sub edx, ecx
    mov edi, edx
    rep movsb
    mov [VLEN], edx
    ; the pages
    mov eax, [ebp]
    mov [PTAB + 0x50 * 4], eax
    mov eax, [ebp + 4]
    mov [PTAB + 0x51 * 4], eax
    mov dword [PTAB + 0x41 * 4], FEND | 6
    mov eax, cr3
    mov cr3, eax
    cmp dword [ebp + 8], DP + 0x10E      ; the warm state
    jne .cold
    mov eax, [DP + 0x100]
    mov eax, [DP + 0x110]
    mov eax, [DP2]
.cold:
%if MODE & 2
    mov eax, 0x7F000
    mov dr0, eax
    mov eax, 0x401
    mov dr7, eax
%endif
    xor eax, eax
    mov dr6, eax
    mov eax, [VSEL]
    push eax                             ; SS
    mov eax, [VA]
    add eax, [ebx + 8]
    push eax                             ; ESP
    push dword 0xA02 | ((MODE & 1) << 8) | ((MODE & 4) << 16)
    push dword 0x23
    push edx
    mov esi, [VA]
    mov edi, esi
    mov ebp, esi
    mov eax, 0x2B
    mov fs, ax
    mov eax, [VSEL]
    mov ds, ax
    mov es, ax
    mov ebx, esi
    mov ecx, 2
    mov edx, 0
    mov eax, 0x203
    iretd
next:
    mov esp, 0x38000
    inc dword [VS]
    cmp dword [VS], NSTATE
    jb near nexts
    inc dword [VX]
    cmp dword [VX], NX
    jb near nextx
    jmp near lv_end
align 4
stab:   ; the entries of DP and DP2, the operand's address, the selector of DS, ES, SS
    dd DP | 7, DP2 | 7, DP + 0x104, 0x2B
    dd DP | 6, DP2 | 7, DP + 0x104, 0x2B
    dd DP | 5, DP2 | 7, DP + 0x104, 0x2B
    dd DP | 7, DP2 | 6, DP + 0xFFE, 0x2B
    dd DP | 7, DP2 | 5, DP + 0xFFE, 0x2B
    dd DP | 6, DP2 | 7, DP + 0xFFE, 0x2B
    dd DP | 5, DP2 | 6, DP + 0xFFE, 0x2B
    dd DP | 7, DP2 | 7, DP + 0xFFE, 0x33
    dd DP | 7, DP2 | 7, DP2 + 0x10, 0x33
    dd DP | 7, DP2 | 7, DP + 0x10E, 0x2B
pr0: nop
pr1: imul ebp, ebp, 1
    imul ebp, ebp, 1
pr2: mov [0x23900], eax
    imul ebp, ebp, 1
pr3:
align 4
ptab: dd CODE_BASE + pr0, pr1 - pr0, CODE_BASE + pr1, pr2 - pr1, CODE_BASE + pr2, pr3 - pr2
align 8
lv_gdt:
    dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10
    DESC TS, 0x67, 0x89, 0x0                ; 18
    DESC 0, 0xFFFFF, 0xFB, 0xC              ; 20 code, level 3
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 28 data, level 3
    DESC 0, 0x50, 0xF3, 0xC                 ; 30 data, level 3, ends with the page DP
lv_gdte:
lv_gd: dw lv_gdte - lv_gdt - 1
    dd G2
lv_id: dw 0x4A * 8 - 1
    dd I2
align 4

slist: dd 0, 1, 2, 3, 4, 5, 6, 7, 8, 9
NSTATE equ 10
NX equ 49
xp0:
xb0: mov [edi], eax
xe0:
xp1:
xb1: mov byte [edi], 0x5A
xe1:
xp2:
xb2: push eax
xe2:
xp3:
xb3: pushfd
xe3:
xp4:
xb4: push dword [esi]
xe4:
xp5:
xb5: enter 0, 1
xe5:
xp6:
xb6: stosd
xe6:
xp7:
xb7: movsd
xe7:
xp8:
xb8: rep movsw
xe8:
xp9:
xb9: dec word [edi]
xe9:
xp10:
xb10: xchg [edi], cl
xe10:
xp11:
xb11: or [edi], ecx
xe11:
xp12:
xb12: lock add [edi], ecx
xe12:
xp13:
xb13: rcr dword [edi], 1
xe13:
xp14:
xb14: setz [edi]
xe14:
xp15:
xb15: str [edi]
xe15:
xp16:
xb16: pop word [edi + 2]
xe16:
xp17:
    fninit
    fld1
    fld1
    fldpi
xb17: fstp qword [edi]
xe17:
xp18:
    fninit
    fld1
    fld1
    fldpi
xb18: fistp qword [edi]
xe18:
xp19:
    fninit
    fld1
    fld1
    fldpi
xb19: fnstenv [edi]
xe19:
xp20:
xb20: mov cl, [esi]
xe20:
xp21:
xb21: cmp ecx, [esi]
xe21:
xp22:
xb22: lodsd
xe22:
xp23:
xb23: cmpsd
xe23:
xp24:
xb24: cmp dword [esi], 9
xe24:
xp25:
xb25: and ecx, [esi]
xe25:
xp26:
xb26: div dword [esi]
xe26:
xp27:
xb27: pop cx
xe27:
xp28:
xb28: popfw
xe28:
xp29:
xb29: pop ss
xe29:
xp30:
xb30: iretd
xe30:
xp31:
xb31: call far [esi]
xe31:
xp32:
    fninit
    fld1
    fld1
    fldpi
xb32: fild dword [esi]
xe32:
xp33:
    fninit
    fld1
    fld1
    fldpi
xb33: fcom dword [esi]
xe33:
xp34:
xb34: frstor [esi]
xe34:
xp35:
xb35: lgs ecx, [esi]
xe35:
xp36:
xb36: verr [esi]
xe36:
xp37:
xb37: mov ss, [esi]
xe37:
xp38:
xb38: div dl
xe38:
xp39:
xb39: int3
xe39:
xp40:
xb40: ud2
xe40:
xp41:
xb41: in al, 0x20
xe41:
xp42:
xb42: lmsw ax
xe42:
xp43:
xb43: mov ds, bx
xe43:
xp44:
xb44: arpl [edi], cx
xe44:
xp45:
xb45: jmp short $ + 2
xe45:
xp46:
xb46: loop $ + 2
xe46:
xp47:
    fninit
    fldcw [0x23A0C]
    fld1
    fldz
    fdivp
xb47: fwait
xe47:
xp48:
    fninit
    fldcw [0x23A0C]
    fld1
    fldz
    fdivp
xb48: fld dword [esi]
xe48:
align 4
xtab:
    dd CODE_BASE + xp0, xe0 - xp0, 0, 0xFD7FD5, 0, 0    ; 0 mov [edi], eax
    dd CODE_BASE + xp1, xe1 - xp1, 0, 0xFD7FD5, 0, 0    ; 1 mov byte [edi], 0x5A
    dd CODE_BASE + xp2, xe2 - xp2, 4, 0xFD7FD5, 0, 0    ; 2 push eax
    dd CODE_BASE + xp3, xe3 - xp3, 4, 0xFD7FD5, 0, 0    ; 3 pushfd
    dd CODE_BASE + xp4, xe4 - xp4, 4, 0xFD7FD5, 0, 0    ; 4 push dword [esi]
    dd CODE_BASE + xp5, xe5 - xp5, 8, 0xFD7FD5, 0, 0    ; 5 enter 0, 1
    dd CODE_BASE + xp6, xe6 - xp6, 0, 0xFD7FD5, 0, 0    ; 6 stosd
    dd CODE_BASE + xp7, xe7 - xp7, 0, 0xFD7FD5, 0, 0    ; 7 movsd
    dd CODE_BASE + xp8, xe8 - xp8, 0, 0xFD7FD5, 0, 0    ; 8 rep movsw
    dd CODE_BASE + xp9, xe9 - xp9, 0, 0xFD7FD5, 8, 0    ; 9 dec word [edi]
    dd CODE_BASE + xp10, xe10 - xp10, 0, 0xFD7FD5, 8, 0    ; 10 xchg [edi], cl
    dd CODE_BASE + xp11, xe11 - xp11, 0, 0xFD7FC5, 8, 0    ; 11 or [edi], ecx
    dd CODE_BASE + xp12, xe12 - xp12, 0, 0xFD7FD5, 8, 0    ; 12 lock add [edi], ecx
    dd CODE_BASE + xp13, xe13 - xp13, 0, 0xFD7FD5, 8, 0    ; 13 rcr dword [edi], 1
    dd CODE_BASE + xp14, xe14 - xp14, 0, 0xFD7FD5, 0, 0    ; 14 setz [edi]
    dd CODE_BASE + xp15, xe15 - xp15, 0, 0xFD7FD5, 0, 0    ; 15 str [edi]
    dd CODE_BASE + xp16, xe16 - xp16, 0, 0xFD7FD5, 0, 0    ; 16 pop word [edi + 2]
    dd CODE_BASE + xp17, xe17 - xp17, 0, 0xFD7FD5, 2, 0    ; 17 fstp qword [edi]
    dd CODE_BASE + xp18, xe18 - xp18, 0, 0xFD7FD5, 2, 0    ; 18 fistp qword [edi]
    dd CODE_BASE + xp19, xe19 - xp19, 0, 0xFD7FD5, 6, 0    ; 19 fnstenv [edi]
    dd CODE_BASE + xp20, xe20 - xp20, 0, 0xFD7FD5, 0, 0    ; 20 mov cl, [esi]
    dd CODE_BASE + xp21, xe21 - xp21, 0, 0xFD7FD5, 0, 0    ; 21 cmp ecx, [esi]
    dd CODE_BASE + xp22, xe22 - xp22, 0, 0xFD7FD5, 0, 0    ; 22 lodsd
    dd CODE_BASE + xp23, xe23 - xp23, 0, 0xFD7FD5, 0, 0    ; 23 cmpsd
    dd CODE_BASE + xp24, xe24 - xp24, 0, 0xFD7FD5, 0, 0    ; 24 cmp dword [esi], 9
    dd CODE_BASE + xp25, xe25 - xp25, 0, 0xFD7FC5, 0, 0    ; 25 and ecx, [esi]
    dd CODE_BASE + xp26, xe26 - xp26, 0, 0xFD7700, 0, 0    ; 26 div dword [esi]
    dd CODE_BASE + xp27, xe27 - xp27, 0, 0xFD7FD5, 0, 0    ; 27 pop cx
    dd CODE_BASE + xp28, xe28 - xp28, 0, 0xFD7FD5, 0, 0    ; 28 popfw
    dd CODE_BASE + xp29, xe29 - xp29, 0, 0xFD7FD5, 0, 0    ; 29 pop ss
    dd CODE_BASE + xp30, xe30 - xp30, 0, 0xFD7FD5, 1, 0    ; 30 iretd
    dd CODE_BASE + xp31, xe31 - xp31, 0, 0xFD7FD5, 1, 0    ; 31 call far [esi]
    dd CODE_BASE + xp32, xe32 - xp32, 0, 0xFD7FD5, 2, 0    ; 32 fild dword [esi]
    dd CODE_BASE + xp33, xe33 - xp33, 0, 0xFD7FD5, 2, 0    ; 33 fcom dword [esi]
    dd CODE_BASE + xp34, xe34 - xp34, 0, 0xFD7FD5, 4, 0    ; 34 frstor [esi]
    dd CODE_BASE + xp35, xe35 - xp35, 0, 0xFD7FD5, 0, 0    ; 35 lgs ecx, [esi]
    dd CODE_BASE + xp36, xe36 - xp36, 0, 0xFD7FD5, 0, 0    ; 36 verr [esi]
    dd CODE_BASE + xp37, xe37 - xp37, 0, 0xFD7FD5, 0, 0    ; 37 mov ss, [esi]
    dd CODE_BASE + xp38, xe38 - xp38, 0, 0xFD7700, 0, 0    ; 38 div dl
    dd CODE_BASE + xp39, xe39 - xp39, 0, 0xFD7FD5, 0, 0    ; 39 int3
    dd CODE_BASE + xp40, xe40 - xp40, 0, 0xFD7FD5, 0, 0    ; 40 ud2
    dd CODE_BASE + xp41, xe41 - xp41, 0, 0xFD7FD5, 0, 0    ; 41 in al, 0x20
    dd CODE_BASE + xp42, xe42 - xp42, 0, 0xFD7FD5, 0, 0    ; 42 lmsw ax
    dd CODE_BASE + xp43, xe43 - xp43, 0, 0xFD7FD5, 0, 0    ; 43 mov ds, bx
    dd CODE_BASE + xp44, xe44 - xp44, 0, 0xFD7FD5, 8, 0    ; 44 arpl [edi], cx
    dd CODE_BASE + xp45, xe45 - xp45, 0, 0xFD7FD5, 0, 0    ; 45 jmp short $ + 2
    dd CODE_BASE + xp46, xe46 - xp46, 0, 0xFD7FD5, 0, 0    ; 46 loop $ + 2
    dd CODE_BASE + xp47, xe47 - xp47, 0, 0xFD7FD5, 0, 0    ; 47 fwait
    dd CODE_BASE + xp48, xe48 - xp48, 0, 0xFD7FD5, 0, 0    ; 48 fld dword [esi]
lv_end:

    mov al, 1
    out STATUS_PORT, al
    hlt
