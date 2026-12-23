; p2i_segld1.asm - P2i Lab (seg1): the instruction right behind a load of a segment register (MOV, POP, Lxx), 32-bit protected mode.
; Written by gen_p2i_segld.py: 635 pairs, each with several descriptors: Accessed set or clear (a short limit), read only, null, in the LDT.
; Kinds of round (p2i_segld: 0; p2i_segld1: 1 and 3; p2i_segld2: 2): 0 plain; 1 under the trap flag (the handler notes and reloads every segment register); 2 an interrupt a few clocks
; ahead (the handler reloads them too; its place is not part of the result); 3 the data's page is not there (the handler brings it,
; reloads the segment registers, and the instruction starts again).
; Port E4: a sum of every register, flag, segment register, fault and of the data, after each load of the list; after each kind of round
; its number and the number of pairs. Status port E0 = 01. The words must be the same on a processor without the lever, and with
; +p2i_ldfend_off, +p2i_seg1ss_off, +p2i_ldf_off.
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
SIGNAL_PORT equ 0xE8
SIGNAL_CYCLES_PORT equ 0xEC
SIGNAL_VECTOR_PORT equ 0xF4
CODEB   equ 0x00010000
GDT     equ 0x00060000              ; linear addresses: DS is flat outside of the pairs
LDT     equ 0x00060800
IDT     equ 0x00061000
PTAB    equ 0x00001000              ; the bench's page table (identity, 128 pages)
BA      equ 0x00070000              ; the data of the descriptors, the pair's stack 800h above when SS takes them
BB      equ 0x00072010
BC      equ 0x00074004
BN      equ 0x00076000
STKB    equ 0x00068000
SP0     equ 0x800
FLAT    equ 0x10
OTHER   equ 0x68

start:
    cli
    cld
    mov esp, STKB + SP0
    mov edi, GDT
    mov esi, CODEB + gdt0
    mov ecx, (gdt0_end - gdt0) / 4
    rep movsd
    mov edi, LDT
    mov esi, CODEB + ldt0
    mov ecx, 4
    rep movsd
    lgdt [CODEB + gdtr]
    mov ax, 0x60
    lldt ax
    xor ecx, ecx                         ; the IDT: 32-bit interrupt gates
idtl:
    lea eax, [ecx * 8 + hv]
    mov edx, eax
    and eax, 0xFFFF
    or eax, 0x00080000
    mov [IDT + ecx * 8], eax
    mov eax, edx
    and eax, 0xFFFF0000
    mov ax, 0xEE00
    mov [IDT + ecx * 8 + 4], eax
    inc ecx
    cmp ecx, 0x50
    jb idtl
    lidt [CODEB + idtr]
    jmp 0x08:reload
reload:
    mov ax, OTHER
    mov ss, ax
    mov esp, SP0
    mov ax, FLAT
    mov ds, ax
    mov es, ax
    fninit
    fld1
    fnclex
    mov al, 0x20
    out SIGNAL_VECTOR_PORT, al
    mov edi, BA
    call fill
    mov edi, BB
    call fill
    mov edi, BC
    call fill
    mov edi, BN
    call fill
    mov dword [CODEB + knum], 0
round:
    mov eax, [CODEB + knum]
    mov eax, [CODEB + eax * 4 + klist]
    mov [CODEB + kind], eax
    mov ecx, 200                         ; (an interrupt of the round before may still wait)
    sti
.w: dec ecx
    jnz .w
    cli
    mov dword [CODEB + desc], 0
    mov dword [CODEB + pcnt], 0
dloop:
    mov dword [CODEB + pair], 0
    mov dword [CODEB + grp], 0
    mov dword [CODEB + hash], 0x1234567
ploop:
    mov eax, [CODEB + pair]
    cmp dword [CODEB + kind], 0          ; the rounds 1 to 3: descriptors 0 and 1 only
    je .go
    cmp dword [CODEB + desc], 2
    jae pend
.go:
    mov dword [CODEB + fcnt], 0
    mov dword [CODEB + dcnt], 0
    jmp dword [CODEB + eax * 4 + table]
pnext:
    mov eax, [CODEB + pair]
    inc eax
    mov [CODEB + pair], eax
    mov ecx, [CODEB + grp]
    cmp eax, [CODEB + ecx * 4 + groups]
    jb ploop
    inc dword [CODEB + grp]
    mov edx, [CODEB + hash]
    xchg eax, edx
    out DATA_PORT, eax
    xchg eax, edx
    cmp eax, NPAIRS
    jb ploop
pend:
    mov eax, [CODEB + desc]
    inc eax
    mov [CODEB + desc], eax
    cmp eax, NDESC
    jb dloop
    mov eax, [CODEB + kind]
    out DATA_PORT, eax
    mov eax, [CODEB + pcnt]
    out DATA_PORT, eax
    mov eax, [CODEB + knum]
    inc eax
    mov [CODEB + knum], eax
    cmp eax, NKIND
    jb round
    mov al, 1
    out STATUS_PORT, al
    hlt
fail:
    mov eax, FLAT
    mov ds, ax
    mov eax, [CODEB + kind]
    out DATA_PORT, eax
    mov eax, [CODEB + desc]
    out DATA_PORT, eax
    mov eax, [CODEB + pair]
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

fill:                                    ; EDI: 35 dwords from the pattern
    mov esi, CODEB + pattern
    mov ecx, 35
    rep movsd
    ret

; the state in front of a pair: the descriptor chosen, not yet Accessed where it says so; the registers; every data segment = OTHER
setup:
    mov byte [GDT + 0x25], 0x92
    mov byte [LDT + 0x0D], 0x92
    mov byte [GDT + 0x3D], 0x92
    mov edx, [CODEB + desc]
    cmp dword [CODEB + pair], FIRSTSS
    jb .d
    add edx, NDESC                       ; SS: descriptors with room for the stack
.d: mov eax, [CODEB + edx * 4 + sels]
    mov [CODEB + selw], eax
    mov [CODEB + fptr + 4], ax
    mov [CODEB + fptr2 + 2], ax
    mov ecx, [CODEB + edx * 4 + bases]
    mov [CODEB + last], ecx
    cmp dword [CODEB + kind], 3
    jne .n
    cmp edx, NDESC
    jae .n
    shr ecx, 12
    and dword [PTAB + ecx * 4], ~1
    invlpg [BA]
    invlpg [BB]
    invlpg [BC]
    invlpg [BN]
.n: mov ebx, 0
    mov ecx, 3
    mov esi, 0x48
    mov edi, 0x50
    mov ebp, 0x60
    mov edx, OTHER
    mov es, dx
    mov fs, dx
    mov gs, dx
    mov ds, dx
    ret

arm:                                     ; the kind of the round
    push eax
    mov eax, [cs:kind]
    cmp eax, 1
    je .tf
    cmp eax, 2
    je .irq
    pop eax
    clc
    ret
.tf:
    pop eax
    pushfd
    or dword [ss:esp], 0x100
    popfd
    clc
    ret
.irq:                                    ; 2 to 42 clocks ahead
    push edx
    push ecx
    mov eax, [cs:pair]
    lea eax, [eax * 8 + 5]
    add eax, [cs:desc]
    xor edx, edx
    mov ecx, 41
    div ecx
    lea eax, [edx + 2]
    out SIGNAL_CYCLES_PORT, ax
    mov al, 1
    out SIGNAL_PORT, al
    pop ecx
    pop edx
    pop eax
    clc
    sti
    ret

leaf:
    ret

; the end of a pair: everything into the sum; DONEW: its data too, then the pattern again
donew:
    cli
    push dword 1
    jmp short dend
done:
    cli
    push dword 0
dend:
    push eax
    pushfd
    push ds
    mov eax, FLAT
    mov ds, ax
    pop eax
    and eax, 0xFFFF
    mov [CODEB + r_ds], eax
    pop eax
    and eax, ~0x300                      ; (IF and TF belong to the round's kind)
    mov [CODEB + r_efl], eax
    pop dword [CODEB + r_eax]
    pop eax
    mov [CODEB + wflag], eax
    mov [CODEB + r_ecx], ecx
    mov [CODEB + r_edx], edx
    mov [CODEB + r_ebx], ebx
    mov [CODEB + r_esi], esi
    mov [CODEB + r_edi], edi
    mov [CODEB + r_ebp], ebp
    mov [CODEB + r_esp], esp
    mov [CODEB + r_es], es
    mov [CODEB + r_fs], fs
    mov [CODEB + r_gs], gs
    mov [CODEB + r_ss], ss
    mov ax, OTHER
    mov ss, ax
    mov esp, SP0
    mov ax, FLAT
    mov es, ax
    cld
    cmp dword [CODEB + kind], 3
    jne .p
    mov ecx, [CODEB + last]              ; the page back in its place
    shr ecx, 12
    or dword [PTAB + ecx * 4], 1
    invlpg [BA]
    invlpg [BB]
    invlpg [BC]
    invlpg [BN]
.p: mov ebx, [CODEB + hash]
%assign k 0
%rep 14
    xor ebx, [CODEB + r_eax + k]
    rol ebx, 7
    lea ebx, [ebx + ebx * 4 + 0x35]
%assign k k + 4
%endrep
    add ebx, [GDT + 0x24]                ; the Accessed bits
    rol ebx, 3
    add ebx, [LDT + 0x0C]
    rol ebx, 3
    add ebx, [GDT + 0x3C]
    rol ebx, 3
    add ebx, [CODEB + fcnt]
    rol ebx, 3
    add ebx, [CODEB + dcnt]
    cmp dword [CODEB + wflag], 0
    je .x
    mov esi, [CODEB + last]
%assign k 0
%rep 35
    add ebx, [esi + k]
    rol ebx, 3
%assign k k + 4
%endrep
    mov edi, BA                          ; (a string instruction may have written another segment's data)
    mov [CODEB + hash], ebx
    mov edi, [CODEB + last]
    call fill
    mov edi, STKB
    add ebx, [edi + 0x50]
    rol ebx, 3
    add ebx, [edi + 0x54]
    mov dword [edi + 0x50], 0x50505050
    mov dword [edi + 0x54], 0x54545454
.x: mov [CODEB + hash], ebx
    inc dword [CODEB + pcnt]
    jmp pnext

; the gates' first level: vector n at hv + 8 n
align 8
hv:
    push byte 0x00
    jmp near hcom
    align 8, nop
    push byte 0x01
    jmp near hcom
    align 8, nop
    push byte 0x02
    jmp near hcom
    align 8, nop
    push byte 0x03
    jmp near hcom
    align 8, nop
    push byte 0x04
    jmp near hcom
    align 8, nop
    push byte 0x05
    jmp near hcom
    align 8, nop
    push byte 0x06
    jmp near hcom
    align 8, nop
    push byte 0x07
    jmp near hcom
    align 8, nop
    push byte 0x08
    jmp near hcom
    align 8, nop
    push byte 0x09
    jmp near hcom
    align 8, nop
    push byte 0x0A
    jmp near hcom
    align 8, nop
    push byte 0x0B
    jmp near hcom
    align 8, nop
    push byte 0x0C
    jmp near hcom
    align 8, nop
    push byte 0x0D
    jmp near hcom
    align 8, nop
    push byte 0x0E
    jmp near hcom
    align 8, nop
    push byte 0x0F
    jmp near hcom
    align 8, nop
    push byte 0x10
    jmp near hcom
    align 8, nop
    push byte 0x11
    jmp near hcom
    align 8, nop
    push byte 0x12
    jmp near hcom
    align 8, nop
    push byte 0x13
    jmp near hcom
    align 8, nop
    push byte 0x14
    jmp near hcom
    align 8, nop
    push byte 0x15
    jmp near hcom
    align 8, nop
    push byte 0x16
    jmp near hcom
    align 8, nop
    push byte 0x17
    jmp near hcom
    align 8, nop
    push byte 0x18
    jmp near hcom
    align 8, nop
    push byte 0x19
    jmp near hcom
    align 8, nop
    push byte 0x1A
    jmp near hcom
    align 8, nop
    push byte 0x1B
    jmp near hcom
    align 8, nop
    push byte 0x1C
    jmp near hcom
    align 8, nop
    push byte 0x1D
    jmp near hcom
    align 8, nop
    push byte 0x1E
    jmp near hcom
    align 8, nop
    push byte 0x1F
    jmp near hcom
    align 8, nop
    push byte 0x20
    jmp near hcom
    align 8, nop
    push byte 0x21
    jmp near hcom
    align 8, nop
    push byte 0x22
    jmp near hcom
    align 8, nop
    push byte 0x23
    jmp near hcom
    align 8, nop
    push byte 0x24
    jmp near hcom
    align 8, nop
    push byte 0x25
    jmp near hcom
    align 8, nop
    push byte 0x26
    jmp near hcom
    align 8, nop
    push byte 0x27
    jmp near hcom
    align 8, nop
    push byte 0x28
    jmp near hcom
    align 8, nop
    push byte 0x29
    jmp near hcom
    align 8, nop
    push byte 0x2A
    jmp near hcom
    align 8, nop
    push byte 0x2B
    jmp near hcom
    align 8, nop
    push byte 0x2C
    jmp near hcom
    align 8, nop
    push byte 0x2D
    jmp near hcom
    align 8, nop
    push byte 0x2E
    jmp near hcom
    align 8, nop
    push byte 0x2F
    jmp near hcom
    align 8, nop
    push byte 0x30
    jmp near hcom
    align 8, nop
    push byte 0x31
    jmp near hcom
    align 8, nop
    push byte 0x32
    jmp near hcom
    align 8, nop
    push byte 0x33
    jmp near hcom
    align 8, nop
    push byte 0x34
    jmp near hcom
    align 8, nop
    push byte 0x35
    jmp near hcom
    align 8, nop
    push byte 0x36
    jmp near hcom
    align 8, nop
    push byte 0x37
    jmp near hcom
    align 8, nop
    push byte 0x38
    jmp near hcom
    align 8, nop
    push byte 0x39
    jmp near hcom
    align 8, nop
    push byte 0x3A
    jmp near hcom
    align 8, nop
    push byte 0x3B
    jmp near hcom
    align 8, nop
    push byte 0x3C
    jmp near hcom
    align 8, nop
    push byte 0x3D
    jmp near hcom
    align 8, nop
    push byte 0x3E
    jmp near hcom
    align 8, nop
    push byte 0x3F
    jmp near hcom
    align 8, nop
    push byte 0x40
    jmp near hcom
    align 8, nop
    push byte 0x41
    jmp near hcom
    align 8, nop
    push byte 0x42
    jmp near hcom
    align 8, nop
    push byte 0x43
    jmp near hcom
    align 8, nop
    push byte 0x44
    jmp near hcom
    align 8, nop
    push byte 0x45
    jmp near hcom
    align 8, nop
    push byte 0x46
    jmp near hcom
    align 8, nop
    push byte 0x47
    jmp near hcom
    align 8, nop
    push byte 0x48
    jmp near hcom
    align 8, nop
    push byte 0x49
    jmp near hcom
    align 8, nop
    push byte 0x4A
    jmp near hcom
    align 8, nop
    push byte 0x4B
    jmp near hcom
    align 8, nop
    push byte 0x4C
    jmp near hcom
    align 8, nop
    push byte 0x4D
    jmp near hcom
    align 8, nop
    push byte 0x4E
    jmp near hcom
    align 8, nop
    push byte 0x4F
    jmp near hcom
    align 8, nop

hcom:                                    ; the stack: vector, [error code], EIP, CS, EFLAGS
    push eax
    mov eax, [ss:esp + 4]
    cmp al, 8
    je .ec
    cmp al, 17
    je .ec
    cmp al, 10
    jb .noec
    cmp al, 14
    jbe .ec
.noec:                                   ; room for a code of zero
    push dword [ss:esp]
    mov eax, [ss:esp + 8]
    mov [ss:esp + 4], eax
    mov dword [ss:esp + 8], 0
.ec:
    push ds
    push es
    push fs
    push gs
    push ecx
    push edx                             ; EDX, ECX, GS +8, FS +12, ES +16, DS +20, EAX +24, vector +28, code +32, EIP +36, CS, EFLAGS +44
    mov eax, FLAT
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov edx, [ss:esp + 28]
    cmp edx, 0x20
    je hirq
    cmp edx, 1
    je hdb
    cmp edx, 0x40
    je hint
    cmp edx, 14
    jne hflt
    cmp dword [CODEB + kind], 3
    jne hflt
    mov ecx, [CODEB + last]              ; the page that the round took away
    shr ecx, 12
    test dword [PTAB + ecx * 4], 1
    jnz hflt
    or dword [PTAB + ecx * 4], 1
    invlpg [BA]
    invlpg [BB]
    invlpg [BC]
    invlpg [BN]
    mov ecx, cr2
    add ecx, [ss:esp + 32]
    add [CODEB + hash], ecx
    rol dword [CODEB + hash], 5
    jmp hret
hirq:
    inc dword [CODEB + icnt]
    jmp hret
hint:
    add dword [CODEB + hash], 0x40
    rol dword [CODEB + hash], 9
    jmp hret
hdb:                                     ; a trap: where, and what the segment registers hold
    inc dword [CODEB + dcnt]
    mov ecx, [CODEB + hash]
    xor ecx, [ss:esp + 36]
    rol ecx, 5
%assign k 8
%rep 4
    movzx eax, word [ss:esp + k]
    add ecx, eax
    rol ecx, 5
%assign k k + 4
%endrep
    mov [CODEB + hash], ecx
    xor ecx, ecx
    mov dr6, ecx
    mov ecx, [ss:esp + 36]               ; the trap flag goes at the end of the pair
    cmp ecx, done
    je .end
    cmp ecx, donew
    jne hret
.end:
    and dword [ss:esp + 44], ~0x100
hret:
    pop edx
    pop ecx
    pop gs
    pop fs
    pop es
    pop ds
    pop eax
    add esp, 8
    iretd
hflt:                                    ; a fault: what, where, its code; the pair is over
    mov ecx, [CODEB + hash]
    xor ecx, edx
    rol ecx, 5
    add ecx, [ss:esp + 32]
    rol ecx, 5
    add ecx, [ss:esp + 36]
    rol ecx, 5
    mov [CODEB + hash], ecx
    inc dword [CODEB + fcnt]
    cmp dword [CODEB + fcnt], 1
    jne near fail
    mov dword [ss:esp + 36], done
    and dword [ss:esp + 44], ~0x100
    jmp hret

align 4
gdtr:   dw gdt0_end - gdt0 - 1
        dd GDT
align 4
idtr:   dw 0x50 * 8 - 1
        dd IDT
align 4
%macro DESC 4                            ; base, limit (20 bits), access, G D 0 0
    dw (%2) & 0xFFFF, (%1) & 0xFFFF
    db ((%1) >> 16) & 0xFF, %3, (((%2) >> 16) & 0xF) | (%4), ((%1) >> 24) & 0xFF
%endmacro
gdt0:
    dd 0, 0
    DESC CODEB, 0xFFFFF, 0x9B, 0xC0      ; 08 the code
    DESC 0, 0xFFFFF, 0x93, 0xC0          ; 10 flat data
    DESC BA, 0x00FFF, 0x93, 0x40         ; 18 A: Accessed
    DESC BB, 0x0007F, 0x92, 0x40         ; 20 B: not Accessed, a short limit
    DESC BC, 0x00000, 0x91, 0xC0         ; 28 C: read only, one page
    DESC BA, 0x0FFFF, 0x93, 0x00         ; 30 a 16-bit stack
    DESC BB, 0xFFFFF, 0x92, 0xC0         ; 38 flat from another base, not Accessed
    DESC BA, 0x0FFFF, 0x13, 0x40         ; 40 not present
    DESC BB, 0x00FFF, 0x97, 0x40         ; 48 expand down
    DESC CODEB, 0x0FFFF, 0x98, 0x40      ; 50 execute only
    DESC BC, 0x0007F, 0x93, 0x40         ; 58
    DESC LDT, 0x0000F, 0x82, 0x00        ; 60 the LDT
    DESC STKB, 0xFFFFF, 0x93, 0xC0       ; 68 OTHER
gdt0_end:
ldt0:
    dd 0, 0
    DESC BC, 0x00FFF, 0x92, 0x40         ; 0C in the LDT, not Accessed
NDESC equ 5
sels:   dd 0x18, 0x20, 0x28, 0x00, 0x0C
        dd 0x18, 0x38, 0x30, 0x40, 0x0C  ; for SS
bases:  dd BA, BB, BC, BN, BC
        dd BA, BB, BA, BA, BC
kind:   dd 0
knum:   dd 0
klist:  dd 1, 3
desc:   dd 0
pair:   dd 0
grp:    dd 0
hash:   dd 0
fcnt:   dd 0
dcnt:   dd 0
icnt:   dd 0
pcnt:   dd 0
last:   dd 0
wflag:  dd 0
selw:   dd 0
selx:   dd OTHER
fptr:   dd 0x40, 0
fptr2:  dw 0x40, 0
fptx:   dd 0x44, OTHER
r_eax:  dd 0
r_ecx:  dd 0
r_edx:  dd 0
r_ebx:  dd 0
r_esi:  dd 0
r_edi:  dd 0
r_ebp:  dd 0
r_esp:  dd 0
r_efl:  dd 0
r_es:   dd 0
r_ds:   dd 0
r_fs:   dd 0
r_gs:   dd 0
r_ss:   dd 0
pattern:
    dd 0x10203040, 0x05070B09, 0xA1E26427, 0x3D4D87FB, 0xAAB2026E, 0x574150DC, 0
    dd 0x7FFFFFFF, 0x99, OTHER, done, leaf, 0x5F6DDA26, 0xEEBC47D2
    dd 0x18, 0x1240AFA2, 8, 0x11, 0x7CFE890B, 0xA0D22476, 0x1B4591DB
    dd 0x69B33E6A, 0x3768D054, 0xEE1B0D8D, 0xC462B4C4, 0x8D579B9F, 0xABF476F8, 0x7F8FE21C
    dd 0xF2FD4696, 0x60A9D5E5, 0x163BBFB3, 0xC878F969, 0x10203040, 0x05070B09, 0xA1E26427
NPAIRS  equ 635
FIRSTSS equ 484
NKIND   equ 2
groups: dd 79, 158, 237, 261, 285, 309, 388, 412, 436, 460, 484, 563, 587, 611, 635
table:
    dd c0, c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11
    dd c12, c13, c14, c15, c16, c17, c18, c19, c20, c21, c22, c23
    dd c24, c25, c26, c27, c28, c29, c30, c31, c32, c33, c34, c35
    dd c36, c37, c38, c39, c40, c41, c42, c43, c44, c45, c46, c47
    dd c48, c49, c50, c51, c52, c53, c54, c55, c56, c57, c58, c59
    dd c60, c61, c62, c63, c64, c65, c66, c67, c68, c69, c70, c71
    dd c72, c73, c74, c75, c76, c77, c78, c79, c80, c81, c82, c83
    dd c84, c85, c86, c87, c88, c89, c90, c91, c92, c93, c94, c95
    dd c96, c97, c98, c99, c100, c101, c102, c103, c104, c105, c106, c107
    dd c108, c109, c110, c111, c112, c113, c114, c115, c116, c117, c118, c119
    dd c120, c121, c122, c123, c124, c125, c126, c127, c128, c129, c130, c131
    dd c132, c133, c134, c135, c136, c137, c138, c139, c140, c141, c142, c143
    dd c144, c145, c146, c147, c148, c149, c150, c151, c152, c153, c154, c155
    dd c156, c157, c158, c159, c160, c161, c162, c163, c164, c165, c166, c167
    dd c168, c169, c170, c171, c172, c173, c174, c175, c176, c177, c178, c179
    dd c180, c181, c182, c183, c184, c185, c186, c187, c188, c189, c190, c191
    dd c192, c193, c194, c195, c196, c197, c198, c199, c200, c201, c202, c203
    dd c204, c205, c206, c207, c208, c209, c210, c211, c212, c213, c214, c215
    dd c216, c217, c218, c219, c220, c221, c222, c223, c224, c225, c226, c227
    dd c228, c229, c230, c231, c232, c233, c234, c235, c236, c237, c238, c239
    dd c240, c241, c242, c243, c244, c245, c246, c247, c248, c249, c250, c251
    dd c252, c253, c254, c255, c256, c257, c258, c259, c260, c261, c262, c263
    dd c264, c265, c266, c267, c268, c269, c270, c271, c272, c273, c274, c275
    dd c276, c277, c278, c279, c280, c281, c282, c283, c284, c285, c286, c287
    dd c288, c289, c290, c291, c292, c293, c294, c295, c296, c297, c298, c299
    dd c300, c301, c302, c303, c304, c305, c306, c307, c308, c309, c310, c311
    dd c312, c313, c314, c315, c316, c317, c318, c319, c320, c321, c322, c323
    dd c324, c325, c326, c327, c328, c329, c330, c331, c332, c333, c334, c335
    dd c336, c337, c338, c339, c340, c341, c342, c343, c344, c345, c346, c347
    dd c348, c349, c350, c351, c352, c353, c354, c355, c356, c357, c358, c359
    dd c360, c361, c362, c363, c364, c365, c366, c367, c368, c369, c370, c371
    dd c372, c373, c374, c375, c376, c377, c378, c379, c380, c381, c382, c383
    dd c384, c385, c386, c387, c388, c389, c390, c391, c392, c393, c394, c395
    dd c396, c397, c398, c399, c400, c401, c402, c403, c404, c405, c406, c407
    dd c408, c409, c410, c411, c412, c413, c414, c415, c416, c417, c418, c419
    dd c420, c421, c422, c423, c424, c425, c426, c427, c428, c429, c430, c431
    dd c432, c433, c434, c435, c436, c437, c438, c439, c440, c441, c442, c443
    dd c444, c445, c446, c447, c448, c449, c450, c451, c452, c453, c454, c455
    dd c456, c457, c458, c459, c460, c461, c462, c463, c464, c465, c466, c467
    dd c468, c469, c470, c471, c472, c473, c474, c475, c476, c477, c478, c479
    dd c480, c481, c482, c483, c484, c485, c486, c487, c488, c489, c490, c491
    dd c492, c493, c494, c495, c496, c497, c498, c499, c500, c501, c502, c503
    dd c504, c505, c506, c507, c508, c509, c510, c511, c512, c513, c514, c515
    dd c516, c517, c518, c519, c520, c521, c522, c523, c524, c525, c526, c527
    dd c528, c529, c530, c531, c532, c533, c534, c535, c536, c537, c538, c539
    dd c540, c541, c542, c543, c544, c545, c546, c547, c548, c549, c550, c551
    dd c552, c553, c554, c555, c556, c557, c558, c559, c560, c561, c562, c563
    dd c564, c565, c566, c567, c568, c569, c570, c571, c572, c573, c574, c575
    dd c576, c577, c578, c579, c580, c581, c582, c583, c584, c585, c586, c587
    dd c588, c589, c590, c591, c592, c593, c594, c595, c596, c597, c598, c599
    dd c600, c601, c602, c603, c604, c605, c606, c607, c608, c609, c610, c611
    dd c612, c613, c614, c615, c616, c617, c618, c619, c620, c621, c622, c623
    dd c624, c625, c626, c627, c628, c629, c630, c631, c632, c633, c634
align 16
c0:
    call setup
    call arm
    mov es, ax
    mov ecx, [es:ebx]
    jmp near done
c1:
    call setup
    call arm
    mov es, ax
    mov ecx, [es:ebx + 0x7D]
    jmp near done
c2:
    call setup
    call arm
    mov es, ax
    mov cl, [es:ebx + 0x7F]
    jmp near done
c3:
    call setup
    call arm
    mov es, ax
    mov [es:ebx], edx
    jmp near donew
c4:
    call setup
    call arm
    mov es, ax
    add [es:ebx + 8], edx
    jmp near donew
c5:
    call setup
    call arm
    mov es, ax
    push es
    jmp near done
c6:
    call setup
    call arm
    mov es, ax
    mov ecx, es
    jmp near done
c7:
    call setup
    call arm
    mov es, ax
    mov es, dx
    jmp near done
c8:
    call setup
    call arm
    mov es, ax
    inc ecx
    jmp near done
c9:
    call setup
    call arm
    mov es, ax
    cmp [es:ebx + 12], edx
    jmp near done
c10:
    call setup
    call arm
    mov es, ax
    push dword [cs:selx]
    pop es
    jmp near done
c11:
    call setup
    call arm
    mov es, ax
    fld dword [es:ebx + 4]
    fstp st0
    jmp near done
c12:
    call setup
    call arm
    mov es, ax
    es lodsd
    jmp near done
c13:
    call setup
    call arm
    mov es, ax
    les esi, [cs:fptx]
    jmp near done
c14:
    call setup
    call arm
    mov es, ax
    mov ecx, eax
    jmp near done
c15:
    call setup
    call arm
    mov es, ax
    ud2
    jmp near done
c16:
    call setup
    call arm
    mov es, ax
    jmp short $ + 2
    jmp near done
c17:
    call setup
    call arm
    mov es, ax
    push dword [es:ebx + 4]
    jmp near done
c18:
    call setup
    call arm
    mov es, ax
    mov [es:ebx + 0x34], es
    jmp near donew
c19:
    call setup
    call arm
    mov es, ax
    call near leaf
    jmp near done
c20:
    call setup
    call arm
    mov es, ax
    mov ecx, [es:ebx + 0x1000]
    jmp near done
c21:
    call setup
    call arm
    mov es, ax
    int 0x40
    jmp near done
c22:
    call setup
    call arm
    mov es, ax
    mov dword [es:ebx + 0x7D], 7
    jmp near donew
c23:
    call setup
    call arm
    mov es, ax
    jz short $ + 2
    jmp near done
c24:
    call setup
    call arm
    mov es, ax
    movzx ecx, word [es:ebx + 0x1F]
    jmp near done
c25:
    call setup
    call arm
    mov es, ax
    movsx ecx, byte [es:ebx + 3]
    jmp near done
c26:
    call setup
    call arm
    mov es, ax
    mov [es:ebx + 0x7E], dx
    jmp near donew
c27:
    call setup
    call arm
    mov es, ax
    mov byte [es:ebx + 5], 0x5A
    jmp near donew
c28:
    call setup
    call arm
    mov es, ax
    add ecx, [es:ebx + 8]
    jmp near done
c29:
    call setup
    call arm
    mov es, ax
    xor byte [es:ebx + 0x7F], 0x11
    jmp near donew
c30:
    call setup
    call arm
    mov es, ax
    inc word [es:ebx + 0x7F]
    jmp near donew
c31:
    call setup
    call arm
    mov es, ax
    mov cx, es
    jmp near done
c32:
    call setup
    call arm
    mov es, ax
    pop dword [es:ebx + 16]
    jmp near donew
c33:
    call setup
    call arm
    mov es, ax
    nop
    jmp near done
c34:
    call setup
    call arm
    mov es, ax
    lea ecx, [es:ebx + 4]
    jmp near done
c35:
    call setup
    call arm
    mov es, ax
    es movsb
    jmp near donew
c36:
    call setup
    call arm
    mov es, ax
    es cmpsb
    jmp near done
c37:
    call setup
    call arm
    mov es, ax
    stosd
    jmp near donew
c38:
    call setup
    call arm
    mov es, ax
    scasb
    jmp near done
c39:
    call setup
    call arm
    mov es, ax
    es xlatb
    jmp near done
c40:
    call setup
    call arm
    mov es, ax
    movsd
    jmp near donew
c41:
    call setup
    call arm
    mov es, ax
    rep stosb
    jmp near donew
c42:
    call setup
    call arm
    mov es, ax
    rep movsd
    jmp near donew
c43:
    call setup
    call arm
    mov es, ax
    fild word [es:ebx + 0x7F]
    fnclex
    ffree st0
    fincstp
    jmp near done
c44:
    call setup
    call arm
    mov es, ax
    fnstcw [es:ebx + 6]
    jmp near donew
c45:
    call setup
    call arm
    mov es, ax
    fst qword [es:ebx + 0x70]
    fnclex
    jmp near donew
c46:
    call setup
    call arm
    mov es, ax
    les ecx, [es:ebx + 0x20]
    jmp near done
c47:
    call setup
    call arm
    mov es, ax
    lar ecx, eax
    jmp near done
c48:
    call setup
    call arm
    mov es, ax
    lsl ecx, eax
    jmp near done
c49:
    call setup
    call arm
    mov es, ax
    verr ax
    jmp near done
c50:
    call setup
    call arm
    mov es, ax
    verw ax
    jmp near done
c51:
    call setup
    call arm
    mov es, ax
    sgdt [es:ebx + 0x30]
    jmp near donew
c52:
    call setup
    call arm
    mov es, ax
    imul ecx, [es:ebx + 4], 3
    jmp near done
c53:
    call setup
    call arm
    mov es, ax
    bt dword [es:ebx], 5
    jmp near done
c54:
    call setup
    call arm
    mov es, ax
    bts dword [es:ebx], 6
    jmp near donew
c55:
    call setup
    call arm
    mov es, ax
    xchg [es:ebx + 4], ecx
    jmp near donew
c56:
    call setup
    call arm
    mov es, ax
    cmpxchg [es:ebx + 4], ecx
    jmp near donew
c57:
    call setup
    call arm
    mov es, ax
    xadd [es:ebx + 4], ecx
    jmp near donew
c58:
    call setup
    call arm
    mov es, ax
    shl dword [es:ebx + 4], 3
    jmp near donew
c59:
    call setup
    call arm
    mov es, ax
    test dword [es:ebx + 4], 0x80
    jmp near done
c60:
    call setup
    call arm
    mov es, ax
    jmp dword [es:ebx + 0x28]
    jmp near done
c61:
    call setup
    call arm
    mov es, ax
    call dword [es:ebx + 0x2C]
    jmp near done
c62:
    call setup
    call arm
    mov es, ax
    pushad
    popad
    jmp near done
c63:
    call setup
    call arm
    mov es, ax
    pushfd
    popfd
    jmp near done
c64:
    call setup
    call arm
    mov es, ax
    enter 8, 0
    leave
    jmp near done
c65:
    call setup
    call arm
    mov es, ax
    bound ecx, [es:ebx + 0x18]
    jmp near done
c66:
    call setup
    call arm
    mov es, ax
    mov ecx, cr0
    jmp near done
c67:
    call setup
    call arm
    mov es, ax
    cli
    sti
    jmp near done
c68:
    call setup
    call arm
    mov es, ax
    cwde
    jmp near done
c69:
    call setup
    call arm
    mov es, ax
    mov ecx, [es:0xFFFFFFFE]
    jmp near done
c70:
    call setup
    call arm
    mov es, ax
    mov esi, [es:ebx + 0x40]
    mov ecx, [es:esi]
    jmp near done
c71:
    call setup
    call arm
    mov es, ax
    div byte [es:ebx + 0x44]
    jmp near done
c72:
    call setup
    call arm
    mov es, ax
    wait
    jmp near done
c73:
    call setup
    call arm
    mov es, ax
    lock add dword [es:ebx + 8], 1
    jmp near donew
c74:
    call setup
    call arm
    mov es, ax
    bsf ecx, [es:ebx]
    jmp near done
c75:
    call setup
    call arm
    mov es, ax
    mov bx, es
    mov ecx, ebx
    jmp near done
c76:
    call setup
    call arm
    mov es, ax
    verr word [es:ebx + 0x38]
    jmp near done
c77:
    call setup
    call arm
    mov es, ax
    setc byte [es:ebx + 9]
    jmp near donew
c78:
    call setup
    call arm
    mov es, ax
    not dword [es:ebx + 4]
    jmp near donew
c79:
    call setup
    call arm
    mov ds, [cs:selw]
    mov ecx, [ds:ebx]
    jmp near done
c80:
    call setup
    call arm
    mov ds, [cs:selw]
    mov ecx, [ds:ebx + 0x7D]
    jmp near done
c81:
    call setup
    call arm
    mov ds, [cs:selw]
    mov cl, [ds:ebx + 0x7F]
    jmp near done
c82:
    call setup
    call arm
    mov ds, [cs:selw]
    mov [ds:ebx], edx
    jmp near donew
c83:
    call setup
    call arm
    mov ds, [cs:selw]
    add [ds:ebx + 8], edx
    jmp near donew
c84:
    call setup
    call arm
    mov ds, [cs:selw]
    push ds
    jmp near done
c85:
    call setup
    call arm
    mov ds, [cs:selw]
    mov ecx, ds
    jmp near done
c86:
    call setup
    call arm
    mov ds, [cs:selw]
    mov ds, dx
    jmp near done
c87:
    call setup
    call arm
    mov ds, [cs:selw]
    inc ecx
    jmp near done
c88:
    call setup
    call arm
    mov ds, [cs:selw]
    cmp [ds:ebx + 12], edx
    jmp near done
c89:
    call setup
    call arm
    mov ds, [cs:selw]
    push dword [cs:selx]
    pop ds
    jmp near done
c90:
    call setup
    call arm
    mov ds, [cs:selw]
    fld dword [ds:ebx + 4]
    fstp st0
    jmp near done
c91:
    call setup
    call arm
    mov ds, [cs:selw]
    ds lodsd
    jmp near done
c92:
    call setup
    call arm
    mov ds, [cs:selw]
    lds esi, [cs:fptx]
    jmp near done
c93:
    call setup
    call arm
    mov ds, [cs:selw]
    mov ecx, eax
    jmp near done
c94:
    call setup
    call arm
    mov ds, [cs:selw]
    ud2
    jmp near done
c95:
    call setup
    call arm
    mov ds, [cs:selw]
    jmp short $ + 2
    jmp near done
c96:
    call setup
    call arm
    mov ds, [cs:selw]
    push dword [ds:ebx + 4]
    jmp near done
c97:
    call setup
    call arm
    mov ds, [cs:selw]
    mov [ds:ebx + 0x34], ds
    jmp near donew
c98:
    call setup
    call arm
    mov ds, [cs:selw]
    call near leaf
    jmp near done
c99:
    call setup
    call arm
    mov ds, [cs:selw]
    mov ecx, [ds:ebx + 0x1000]
    jmp near done
c100:
    call setup
    call arm
    mov ds, [cs:selw]
    int 0x40
    jmp near done
c101:
    call setup
    call arm
    mov ds, [cs:selw]
    mov dword [ds:ebx + 0x7D], 7
    jmp near donew
c102:
    call setup
    call arm
    mov ds, [cs:selw]
    jz short $ + 2
    jmp near done
c103:
    call setup
    call arm
    mov ds, [cs:selw]
    movzx ecx, word [ds:ebx + 0x1F]
    jmp near done
c104:
    call setup
    call arm
    mov ds, [cs:selw]
    movsx ecx, byte [ds:ebx + 3]
    jmp near done
c105:
    call setup
    call arm
    mov ds, [cs:selw]
    mov [ds:ebx + 0x7E], dx
    jmp near donew
c106:
    call setup
    call arm
    mov ds, [cs:selw]
    mov byte [ds:ebx + 5], 0x5A
    jmp near donew
c107:
    call setup
    call arm
    mov ds, [cs:selw]
    add ecx, [ds:ebx + 8]
    jmp near done
c108:
    call setup
    call arm
    mov ds, [cs:selw]
    xor byte [ds:ebx + 0x7F], 0x11
    jmp near donew
c109:
    call setup
    call arm
    mov ds, [cs:selw]
    inc word [ds:ebx + 0x7F]
    jmp near donew
c110:
    call setup
    call arm
    mov ds, [cs:selw]
    mov cx, ds
    jmp near done
c111:
    call setup
    call arm
    mov ds, [cs:selw]
    pop dword [ds:ebx + 16]
    jmp near donew
c112:
    call setup
    call arm
    mov ds, [cs:selw]
    nop
    jmp near done
c113:
    call setup
    call arm
    mov ds, [cs:selw]
    lea ecx, [ds:ebx + 4]
    jmp near done
c114:
    call setup
    call arm
    mov ds, [cs:selw]
    ds movsb
    jmp near donew
c115:
    call setup
    call arm
    mov ds, [cs:selw]
    ds cmpsb
    jmp near done
c116:
    call setup
    call arm
    mov ds, [cs:selw]
    stosd
    jmp near donew
c117:
    call setup
    call arm
    mov ds, [cs:selw]
    scasb
    jmp near done
c118:
    call setup
    call arm
    mov ds, [cs:selw]
    ds xlatb
    jmp near done
c119:
    call setup
    call arm
    mov ds, [cs:selw]
    movsd
    jmp near donew
c120:
    call setup
    call arm
    mov ds, [cs:selw]
    rep stosb
    jmp near donew
c121:
    call setup
    call arm
    mov ds, [cs:selw]
    rep movsd
    jmp near donew
c122:
    call setup
    call arm
    mov ds, [cs:selw]
    fild word [ds:ebx + 0x7F]
    fnclex
    ffree st0
    fincstp
    jmp near done
c123:
    call setup
    call arm
    mov ds, [cs:selw]
    fnstcw [ds:ebx + 6]
    jmp near donew
c124:
    call setup
    call arm
    mov ds, [cs:selw]
    fst qword [ds:ebx + 0x70]
    fnclex
    jmp near donew
c125:
    call setup
    call arm
    mov ds, [cs:selw]
    les ecx, [ds:ebx + 0x20]
    jmp near done
c126:
    call setup
    call arm
    mov ds, [cs:selw]
    lar ecx, eax
    jmp near done
c127:
    call setup
    call arm
    mov ds, [cs:selw]
    lsl ecx, eax
    jmp near done
c128:
    call setup
    call arm
    mov ds, [cs:selw]
    verr ax
    jmp near done
c129:
    call setup
    call arm
    mov ds, [cs:selw]
    verw ax
    jmp near done
c130:
    call setup
    call arm
    mov ds, [cs:selw]
    sgdt [ds:ebx + 0x30]
    jmp near donew
c131:
    call setup
    call arm
    mov ds, [cs:selw]
    imul ecx, [ds:ebx + 4], 3
    jmp near done
c132:
    call setup
    call arm
    mov ds, [cs:selw]
    bt dword [ds:ebx], 5
    jmp near done
c133:
    call setup
    call arm
    mov ds, [cs:selw]
    bts dword [ds:ebx], 6
    jmp near donew
c134:
    call setup
    call arm
    mov ds, [cs:selw]
    xchg [ds:ebx + 4], ecx
    jmp near donew
c135:
    call setup
    call arm
    mov ds, [cs:selw]
    cmpxchg [ds:ebx + 4], ecx
    jmp near donew
c136:
    call setup
    call arm
    mov ds, [cs:selw]
    xadd [ds:ebx + 4], ecx
    jmp near donew
c137:
    call setup
    call arm
    mov ds, [cs:selw]
    shl dword [ds:ebx + 4], 3
    jmp near donew
c138:
    call setup
    call arm
    mov ds, [cs:selw]
    test dword [ds:ebx + 4], 0x80
    jmp near done
c139:
    call setup
    call arm
    mov ds, [cs:selw]
    jmp dword [ds:ebx + 0x28]
    jmp near done
c140:
    call setup
    call arm
    mov ds, [cs:selw]
    call dword [ds:ebx + 0x2C]
    jmp near done
c141:
    call setup
    call arm
    mov ds, [cs:selw]
    pushad
    popad
    jmp near done
c142:
    call setup
    call arm
    mov ds, [cs:selw]
    pushfd
    popfd
    jmp near done
c143:
    call setup
    call arm
    mov ds, [cs:selw]
    enter 8, 0
    leave
    jmp near done
c144:
    call setup
    call arm
    mov ds, [cs:selw]
    bound ecx, [ds:ebx + 0x18]
    jmp near done
c145:
    call setup
    call arm
    mov ds, [cs:selw]
    mov ecx, cr0
    jmp near done
c146:
    call setup
    call arm
    mov ds, [cs:selw]
    cli
    sti
    jmp near done
c147:
    call setup
    call arm
    mov ds, [cs:selw]
    cwde
    jmp near done
c148:
    call setup
    call arm
    mov ds, [cs:selw]
    mov ecx, [ds:0xFFFFFFFE]
    jmp near done
c149:
    call setup
    call arm
    mov ds, [cs:selw]
    mov esi, [ds:ebx + 0x40]
    mov ecx, [ds:esi]
    jmp near done
c150:
    call setup
    call arm
    mov ds, [cs:selw]
    div byte [ds:ebx + 0x44]
    jmp near done
c151:
    call setup
    call arm
    mov ds, [cs:selw]
    wait
    jmp near done
c152:
    call setup
    call arm
    mov ds, [cs:selw]
    lock add dword [ds:ebx + 8], 1
    jmp near donew
c153:
    call setup
    call arm
    mov ds, [cs:selw]
    bsf ecx, [ds:ebx]
    jmp near done
c154:
    call setup
    call arm
    mov ds, [cs:selw]
    mov bx, ds
    mov ecx, ebx
    jmp near done
c155:
    call setup
    call arm
    mov ds, [cs:selw]
    verr word [ds:ebx + 0x38]
    jmp near done
c156:
    call setup
    call arm
    mov ds, [cs:selw]
    setc byte [ds:ebx + 9]
    jmp near donew
c157:
    call setup
    call arm
    mov ds, [cs:selw]
    not dword [ds:ebx + 4]
    jmp near donew
c158:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    mov ecx, [fs:ebx]
    jmp near done
c159:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    mov ecx, [fs:ebx + 0x7D]
    jmp near done
c160:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    mov cl, [fs:ebx + 0x7F]
    jmp near done
c161:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    mov [fs:ebx], edx
    jmp near donew
c162:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    add [fs:ebx + 8], edx
    jmp near donew
c163:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    push fs
    jmp near done
c164:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    mov ecx, fs
    jmp near done
c165:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    mov fs, dx
    jmp near done
c166:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    inc ecx
    jmp near done
c167:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    cmp [fs:ebx + 12], edx
    jmp near done
c168:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    push dword [cs:selx]
    pop fs
    jmp near done
c169:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    fld dword [fs:ebx + 4]
    fstp st0
    jmp near done
c170:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    fs lodsd
    jmp near done
c171:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    lfs esi, [cs:fptx]
    jmp near done
c172:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    mov ecx, eax
    jmp near done
c173:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    ud2
    jmp near done
c174:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    jmp short $ + 2
    jmp near done
c175:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    push dword [fs:ebx + 4]
    jmp near done
c176:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    mov [fs:ebx + 0x34], fs
    jmp near donew
c177:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    call near leaf
    jmp near done
c178:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    mov ecx, [fs:ebx + 0x1000]
    jmp near done
c179:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    int 0x40
    jmp near done
c180:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    mov dword [fs:ebx + 0x7D], 7
    jmp near donew
c181:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    jz short $ + 2
    jmp near done
c182:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    movzx ecx, word [fs:ebx + 0x1F]
    jmp near done
c183:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    movsx ecx, byte [fs:ebx + 3]
    jmp near done
c184:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    mov [fs:ebx + 0x7E], dx
    jmp near donew
c185:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    mov byte [fs:ebx + 5], 0x5A
    jmp near donew
c186:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    add ecx, [fs:ebx + 8]
    jmp near done
c187:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    xor byte [fs:ebx + 0x7F], 0x11
    jmp near donew
c188:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    inc word [fs:ebx + 0x7F]
    jmp near donew
c189:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    mov cx, fs
    jmp near done
c190:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    pop dword [fs:ebx + 16]
    jmp near donew
c191:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    nop
    jmp near done
c192:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    lea ecx, [fs:ebx + 4]
    jmp near done
c193:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    fs movsb
    jmp near donew
c194:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    fs cmpsb
    jmp near done
c195:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    stosd
    jmp near donew
c196:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    scasb
    jmp near done
c197:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    fs xlatb
    jmp near done
c198:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    movsd
    jmp near donew
c199:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    rep stosb
    jmp near donew
c200:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    rep movsd
    jmp near donew
c201:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    fild word [fs:ebx + 0x7F]
    fnclex
    ffree st0
    fincstp
    jmp near done
c202:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    fnstcw [fs:ebx + 6]
    jmp near donew
c203:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    fst qword [fs:ebx + 0x70]
    fnclex
    jmp near donew
c204:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    les ecx, [fs:ebx + 0x20]
    jmp near done
c205:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    lar ecx, eax
    jmp near done
c206:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    lsl ecx, eax
    jmp near done
c207:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    verr ax
    jmp near done
c208:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    verw ax
    jmp near done
c209:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    sgdt [fs:ebx + 0x30]
    jmp near donew
c210:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    imul ecx, [fs:ebx + 4], 3
    jmp near done
c211:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    bt dword [fs:ebx], 5
    jmp near done
c212:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    bts dword [fs:ebx], 6
    jmp near donew
c213:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    xchg [fs:ebx + 4], ecx
    jmp near donew
c214:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    cmpxchg [fs:ebx + 4], ecx
    jmp near donew
c215:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    xadd [fs:ebx + 4], ecx
    jmp near donew
c216:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    shl dword [fs:ebx + 4], 3
    jmp near donew
c217:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    test dword [fs:ebx + 4], 0x80
    jmp near done
c218:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    jmp dword [fs:ebx + 0x28]
    jmp near done
c219:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    call dword [fs:ebx + 0x2C]
    jmp near done
c220:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    pushad
    popad
    jmp near done
c221:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    pushfd
    popfd
    jmp near done
c222:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    enter 8, 0
    leave
    jmp near done
c223:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    bound ecx, [fs:ebx + 0x18]
    jmp near done
c224:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    mov ecx, cr0
    jmp near done
c225:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    cli
    sti
    jmp near done
c226:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    cwde
    jmp near done
c227:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    mov ecx, [fs:0xFFFFFFFE]
    jmp near done
c228:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    mov esi, [fs:ebx + 0x40]
    mov ecx, [fs:esi]
    jmp near done
c229:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    div byte [fs:ebx + 0x44]
    jmp near done
c230:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    wait
    jmp near done
c231:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    lock add dword [fs:ebx + 8], 1
    jmp near donew
c232:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    bsf ecx, [fs:ebx]
    jmp near done
c233:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    mov bx, fs
    mov ecx, ebx
    jmp near done
c234:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    verr word [fs:ebx + 0x38]
    jmp near done
c235:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    setc byte [fs:ebx + 9]
    jmp near donew
c236:
    call setup
    push dword [cs:selw]
    call arm
    pop fs
    not dword [fs:ebx + 4]
    jmp near donew
c237:
    call setup
    call arm
    mov gs, ax
    mov ecx, [gs:ebx]
    jmp near done
c238:
    call setup
    call arm
    mov gs, ax
    mov ecx, [gs:ebx + 0x7D]
    jmp near done
c239:
    call setup
    call arm
    mov gs, ax
    mov cl, [gs:ebx + 0x7F]
    jmp near done
c240:
    call setup
    call arm
    mov gs, ax
    mov [gs:ebx], edx
    jmp near donew
c241:
    call setup
    call arm
    mov gs, ax
    add [gs:ebx + 8], edx
    jmp near donew
c242:
    call setup
    call arm
    mov gs, ax
    push gs
    jmp near done
c243:
    call setup
    call arm
    mov gs, ax
    mov ecx, gs
    jmp near done
c244:
    call setup
    call arm
    mov gs, ax
    mov gs, dx
    jmp near done
c245:
    call setup
    call arm
    mov gs, ax
    inc ecx
    jmp near done
c246:
    call setup
    call arm
    mov gs, ax
    cmp [gs:ebx + 12], edx
    jmp near done
c247:
    call setup
    call arm
    mov gs, ax
    push dword [cs:selx]
    pop gs
    jmp near done
c248:
    call setup
    call arm
    mov gs, ax
    fld dword [gs:ebx + 4]
    fstp st0
    jmp near done
c249:
    call setup
    call arm
    mov gs, ax
    gs lodsd
    jmp near done
c250:
    call setup
    call arm
    mov gs, ax
    lgs esi, [cs:fptx]
    jmp near done
c251:
    call setup
    call arm
    mov gs, ax
    mov ecx, eax
    jmp near done
c252:
    call setup
    call arm
    mov gs, ax
    ud2
    jmp near done
c253:
    call setup
    call arm
    mov gs, ax
    jmp short $ + 2
    jmp near done
c254:
    call setup
    call arm
    mov gs, ax
    push dword [gs:ebx + 4]
    jmp near done
c255:
    call setup
    call arm
    mov gs, ax
    mov [gs:ebx + 0x34], gs
    jmp near donew
c256:
    call setup
    call arm
    mov gs, ax
    call near leaf
    jmp near done
c257:
    call setup
    call arm
    mov gs, ax
    mov ecx, [gs:ebx + 0x1000]
    jmp near done
c258:
    call setup
    call arm
    mov gs, ax
    int 0x40
    jmp near done
c259:
    call setup
    call arm
    mov gs, ax
    mov dword [gs:ebx + 0x7D], 7
    jmp near donew
c260:
    call setup
    call arm
    mov gs, ax
    jz short $ + 2
    jmp near done
c261:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    mov ecx, [es:ebx]
    jmp near done
c262:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    mov ecx, [es:ebx + 0x7D]
    jmp near done
c263:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    mov cl, [es:ebx + 0x7F]
    jmp near done
c264:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    mov [es:ebx], edx
    jmp near donew
c265:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    add [es:ebx + 8], edx
    jmp near donew
c266:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    push es
    jmp near done
c267:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    mov ecx, es
    jmp near done
c268:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    mov es, dx
    jmp near done
c269:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    inc ecx
    jmp near done
c270:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    cmp [es:ebx + 12], edx
    jmp near done
c271:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    push dword [cs:selx]
    pop es
    jmp near done
c272:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    fld dword [es:ebx + 4]
    fstp st0
    jmp near done
c273:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    es lodsd
    jmp near done
c274:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    les esi, [cs:fptx]
    jmp near done
c275:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    mov ecx, eax
    jmp near done
c276:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    ud2
    jmp near done
c277:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    jmp short $ + 2
    jmp near done
c278:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    push dword [es:ebx + 4]
    jmp near done
c279:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    mov [es:ebx + 0x34], es
    jmp near donew
c280:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    call near leaf
    jmp near done
c281:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    mov ecx, [es:ebx + 0x1000]
    jmp near done
c282:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    int 0x40
    jmp near done
c283:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    mov dword [es:ebx + 0x7D], 7
    jmp near donew
c284:
    call setup
    push dword [cs:selw]
    call arm
    pop es
    jz short $ + 2
    jmp near done
c285:
    call setup
    call arm
    lds edi, [cs:fptr]
    mov ecx, [ds:ebx]
    jmp near done
c286:
    call setup
    call arm
    lds edi, [cs:fptr]
    mov ecx, [ds:ebx + 0x7D]
    jmp near done
c287:
    call setup
    call arm
    lds edi, [cs:fptr]
    mov cl, [ds:ebx + 0x7F]
    jmp near done
c288:
    call setup
    call arm
    lds edi, [cs:fptr]
    mov [ds:ebx], edx
    jmp near donew
c289:
    call setup
    call arm
    lds edi, [cs:fptr]
    add [ds:ebx + 8], edx
    jmp near donew
c290:
    call setup
    call arm
    lds edi, [cs:fptr]
    push ds
    jmp near done
c291:
    call setup
    call arm
    lds edi, [cs:fptr]
    mov ecx, ds
    jmp near done
c292:
    call setup
    call arm
    lds edi, [cs:fptr]
    mov ds, dx
    jmp near done
c293:
    call setup
    call arm
    lds edi, [cs:fptr]
    inc ecx
    jmp near done
c294:
    call setup
    call arm
    lds edi, [cs:fptr]
    cmp [ds:ebx + 12], edx
    jmp near done
c295:
    call setup
    call arm
    lds edi, [cs:fptr]
    push dword [cs:selx]
    pop ds
    jmp near done
c296:
    call setup
    call arm
    lds edi, [cs:fptr]
    fld dword [ds:ebx + 4]
    fstp st0
    jmp near done
c297:
    call setup
    call arm
    lds edi, [cs:fptr]
    ds lodsd
    jmp near done
c298:
    call setup
    call arm
    lds edi, [cs:fptr]
    lds esi, [cs:fptx]
    jmp near done
c299:
    call setup
    call arm
    lds edi, [cs:fptr]
    mov ecx, eax
    jmp near done
c300:
    call setup
    call arm
    lds edi, [cs:fptr]
    ud2
    jmp near done
c301:
    call setup
    call arm
    lds edi, [cs:fptr]
    jmp short $ + 2
    jmp near done
c302:
    call setup
    call arm
    lds edi, [cs:fptr]
    push dword [ds:ebx + 4]
    jmp near done
c303:
    call setup
    call arm
    lds edi, [cs:fptr]
    mov [ds:ebx + 0x34], ds
    jmp near donew
c304:
    call setup
    call arm
    lds edi, [cs:fptr]
    call near leaf
    jmp near done
c305:
    call setup
    call arm
    lds edi, [cs:fptr]
    mov ecx, [ds:ebx + 0x1000]
    jmp near done
c306:
    call setup
    call arm
    lds edi, [cs:fptr]
    int 0x40
    jmp near done
c307:
    call setup
    call arm
    lds edi, [cs:fptr]
    mov dword [ds:ebx + 0x7D], 7
    jmp near donew
c308:
    call setup
    call arm
    lds edi, [cs:fptr]
    jz short $ + 2
    jmp near done
c309:
    call setup
    call arm
    les edi, [cs:fptr]
    mov ecx, [es:ebx]
    jmp near done
c310:
    call setup
    call arm
    les edi, [cs:fptr]
    mov ecx, [es:ebx + 0x7D]
    jmp near done
c311:
    call setup
    call arm
    les edi, [cs:fptr]
    mov cl, [es:ebx + 0x7F]
    jmp near done
c312:
    call setup
    call arm
    les edi, [cs:fptr]
    mov [es:ebx], edx
    jmp near donew
c313:
    call setup
    call arm
    les edi, [cs:fptr]
    add [es:ebx + 8], edx
    jmp near donew
c314:
    call setup
    call arm
    les edi, [cs:fptr]
    push es
    jmp near done
c315:
    call setup
    call arm
    les edi, [cs:fptr]
    mov ecx, es
    jmp near done
c316:
    call setup
    call arm
    les edi, [cs:fptr]
    mov es, dx
    jmp near done
c317:
    call setup
    call arm
    les edi, [cs:fptr]
    inc ecx
    jmp near done
c318:
    call setup
    call arm
    les edi, [cs:fptr]
    cmp [es:ebx + 12], edx
    jmp near done
c319:
    call setup
    call arm
    les edi, [cs:fptr]
    push dword [cs:selx]
    pop es
    jmp near done
c320:
    call setup
    call arm
    les edi, [cs:fptr]
    fld dword [es:ebx + 4]
    fstp st0
    jmp near done
c321:
    call setup
    call arm
    les edi, [cs:fptr]
    es lodsd
    jmp near done
c322:
    call setup
    call arm
    les edi, [cs:fptr]
    les esi, [cs:fptx]
    jmp near done
c323:
    call setup
    call arm
    les edi, [cs:fptr]
    mov ecx, eax
    jmp near done
c324:
    call setup
    call arm
    les edi, [cs:fptr]
    ud2
    jmp near done
c325:
    call setup
    call arm
    les edi, [cs:fptr]
    jmp short $ + 2
    jmp near done
c326:
    call setup
    call arm
    les edi, [cs:fptr]
    push dword [es:ebx + 4]
    jmp near done
c327:
    call setup
    call arm
    les edi, [cs:fptr]
    mov [es:ebx + 0x34], es
    jmp near donew
c328:
    call setup
    call arm
    les edi, [cs:fptr]
    call near leaf
    jmp near done
c329:
    call setup
    call arm
    les edi, [cs:fptr]
    mov ecx, [es:ebx + 0x1000]
    jmp near done
c330:
    call setup
    call arm
    les edi, [cs:fptr]
    int 0x40
    jmp near done
c331:
    call setup
    call arm
    les edi, [cs:fptr]
    mov dword [es:ebx + 0x7D], 7
    jmp near donew
c332:
    call setup
    call arm
    les edi, [cs:fptr]
    jz short $ + 2
    jmp near done
c333:
    call setup
    call arm
    les edi, [cs:fptr]
    movzx ecx, word [es:ebx + 0x1F]
    jmp near done
c334:
    call setup
    call arm
    les edi, [cs:fptr]
    movsx ecx, byte [es:ebx + 3]
    jmp near done
c335:
    call setup
    call arm
    les edi, [cs:fptr]
    mov [es:ebx + 0x7E], dx
    jmp near donew
c336:
    call setup
    call arm
    les edi, [cs:fptr]
    mov byte [es:ebx + 5], 0x5A
    jmp near donew
c337:
    call setup
    call arm
    les edi, [cs:fptr]
    add ecx, [es:ebx + 8]
    jmp near done
c338:
    call setup
    call arm
    les edi, [cs:fptr]
    xor byte [es:ebx + 0x7F], 0x11
    jmp near donew
c339:
    call setup
    call arm
    les edi, [cs:fptr]
    inc word [es:ebx + 0x7F]
    jmp near donew
c340:
    call setup
    call arm
    les edi, [cs:fptr]
    mov cx, es
    jmp near done
c341:
    call setup
    call arm
    les edi, [cs:fptr]
    pop dword [es:ebx + 16]
    jmp near donew
c342:
    call setup
    call arm
    les edi, [cs:fptr]
    nop
    jmp near done
c343:
    call setup
    call arm
    les edi, [cs:fptr]
    lea ecx, [es:ebx + 4]
    jmp near done
c344:
    call setup
    call arm
    les edi, [cs:fptr]
    es movsb
    jmp near donew
c345:
    call setup
    call arm
    les edi, [cs:fptr]
    es cmpsb
    jmp near done
c346:
    call setup
    call arm
    les edi, [cs:fptr]
    stosd
    jmp near donew
c347:
    call setup
    call arm
    les edi, [cs:fptr]
    scasb
    jmp near done
c348:
    call setup
    call arm
    les edi, [cs:fptr]
    es xlatb
    jmp near done
c349:
    call setup
    call arm
    les edi, [cs:fptr]
    movsd
    jmp near donew
c350:
    call setup
    call arm
    les edi, [cs:fptr]
    rep stosb
    jmp near donew
c351:
    call setup
    call arm
    les edi, [cs:fptr]
    rep movsd
    jmp near donew
c352:
    call setup
    call arm
    les edi, [cs:fptr]
    fild word [es:ebx + 0x7F]
    fnclex
    ffree st0
    fincstp
    jmp near done
c353:
    call setup
    call arm
    les edi, [cs:fptr]
    fnstcw [es:ebx + 6]
    jmp near donew
c354:
    call setup
    call arm
    les edi, [cs:fptr]
    fst qword [es:ebx + 0x70]
    fnclex
    jmp near donew
c355:
    call setup
    call arm
    les edi, [cs:fptr]
    les ecx, [es:ebx + 0x20]
    jmp near done
c356:
    call setup
    call arm
    les edi, [cs:fptr]
    lar ecx, eax
    jmp near done
c357:
    call setup
    call arm
    les edi, [cs:fptr]
    lsl ecx, eax
    jmp near done
c358:
    call setup
    call arm
    les edi, [cs:fptr]
    verr ax
    jmp near done
c359:
    call setup
    call arm
    les edi, [cs:fptr]
    verw ax
    jmp near done
c360:
    call setup
    call arm
    les edi, [cs:fptr]
    sgdt [es:ebx + 0x30]
    jmp near donew
c361:
    call setup
    call arm
    les edi, [cs:fptr]
    imul ecx, [es:ebx + 4], 3
    jmp near done
c362:
    call setup
    call arm
    les edi, [cs:fptr]
    bt dword [es:ebx], 5
    jmp near done
c363:
    call setup
    call arm
    les edi, [cs:fptr]
    bts dword [es:ebx], 6
    jmp near donew
c364:
    call setup
    call arm
    les edi, [cs:fptr]
    xchg [es:ebx + 4], ecx
    jmp near donew
c365:
    call setup
    call arm
    les edi, [cs:fptr]
    cmpxchg [es:ebx + 4], ecx
    jmp near donew
c366:
    call setup
    call arm
    les edi, [cs:fptr]
    xadd [es:ebx + 4], ecx
    jmp near donew
c367:
    call setup
    call arm
    les edi, [cs:fptr]
    shl dword [es:ebx + 4], 3
    jmp near donew
c368:
    call setup
    call arm
    les edi, [cs:fptr]
    test dword [es:ebx + 4], 0x80
    jmp near done
c369:
    call setup
    call arm
    les edi, [cs:fptr]
    jmp dword [es:ebx + 0x28]
    jmp near done
c370:
    call setup
    call arm
    les edi, [cs:fptr]
    call dword [es:ebx + 0x2C]
    jmp near done
c371:
    call setup
    call arm
    les edi, [cs:fptr]
    pushad
    popad
    jmp near done
c372:
    call setup
    call arm
    les edi, [cs:fptr]
    pushfd
    popfd
    jmp near done
c373:
    call setup
    call arm
    les edi, [cs:fptr]
    enter 8, 0
    leave
    jmp near done
c374:
    call setup
    call arm
    les edi, [cs:fptr]
    bound ecx, [es:ebx + 0x18]
    jmp near done
c375:
    call setup
    call arm
    les edi, [cs:fptr]
    mov ecx, cr0
    jmp near done
c376:
    call setup
    call arm
    les edi, [cs:fptr]
    cli
    sti
    jmp near done
c377:
    call setup
    call arm
    les edi, [cs:fptr]
    cwde
    jmp near done
c378:
    call setup
    call arm
    les edi, [cs:fptr]
    mov ecx, [es:0xFFFFFFFE]
    jmp near done
c379:
    call setup
    call arm
    les edi, [cs:fptr]
    mov esi, [es:ebx + 0x40]
    mov ecx, [es:esi]
    jmp near done
c380:
    call setup
    call arm
    les edi, [cs:fptr]
    div byte [es:ebx + 0x44]
    jmp near done
c381:
    call setup
    call arm
    les edi, [cs:fptr]
    wait
    jmp near done
c382:
    call setup
    call arm
    les edi, [cs:fptr]
    lock add dword [es:ebx + 8], 1
    jmp near donew
c383:
    call setup
    call arm
    les edi, [cs:fptr]
    bsf ecx, [es:ebx]
    jmp near done
c384:
    call setup
    call arm
    les edi, [cs:fptr]
    mov bx, es
    mov ecx, ebx
    jmp near done
c385:
    call setup
    call arm
    les edi, [cs:fptr]
    verr word [es:ebx + 0x38]
    jmp near done
c386:
    call setup
    call arm
    les edi, [cs:fptr]
    setc byte [es:ebx + 9]
    jmp near donew
c387:
    call setup
    call arm
    les edi, [cs:fptr]
    not dword [es:ebx + 4]
    jmp near donew
c388:
    call setup
    call arm
    lfs edi, [cs:fptr]
    mov ecx, [fs:ebx]
    jmp near done
c389:
    call setup
    call arm
    lfs edi, [cs:fptr]
    mov ecx, [fs:ebx + 0x7D]
    jmp near done
c390:
    call setup
    call arm
    lfs edi, [cs:fptr]
    mov cl, [fs:ebx + 0x7F]
    jmp near done
c391:
    call setup
    call arm
    lfs edi, [cs:fptr]
    mov [fs:ebx], edx
    jmp near donew
c392:
    call setup
    call arm
    lfs edi, [cs:fptr]
    add [fs:ebx + 8], edx
    jmp near donew
c393:
    call setup
    call arm
    lfs edi, [cs:fptr]
    push fs
    jmp near done
c394:
    call setup
    call arm
    lfs edi, [cs:fptr]
    mov ecx, fs
    jmp near done
c395:
    call setup
    call arm
    lfs edi, [cs:fptr]
    mov fs, dx
    jmp near done
c396:
    call setup
    call arm
    lfs edi, [cs:fptr]
    inc ecx
    jmp near done
c397:
    call setup
    call arm
    lfs edi, [cs:fptr]
    cmp [fs:ebx + 12], edx
    jmp near done
c398:
    call setup
    call arm
    lfs edi, [cs:fptr]
    push dword [cs:selx]
    pop fs
    jmp near done
c399:
    call setup
    call arm
    lfs edi, [cs:fptr]
    fld dword [fs:ebx + 4]
    fstp st0
    jmp near done
c400:
    call setup
    call arm
    lfs edi, [cs:fptr]
    fs lodsd
    jmp near done
c401:
    call setup
    call arm
    lfs edi, [cs:fptr]
    lfs esi, [cs:fptx]
    jmp near done
c402:
    call setup
    call arm
    lfs edi, [cs:fptr]
    mov ecx, eax
    jmp near done
c403:
    call setup
    call arm
    lfs edi, [cs:fptr]
    ud2
    jmp near done
c404:
    call setup
    call arm
    lfs edi, [cs:fptr]
    jmp short $ + 2
    jmp near done
c405:
    call setup
    call arm
    lfs edi, [cs:fptr]
    push dword [fs:ebx + 4]
    jmp near done
c406:
    call setup
    call arm
    lfs edi, [cs:fptr]
    mov [fs:ebx + 0x34], fs
    jmp near donew
c407:
    call setup
    call arm
    lfs edi, [cs:fptr]
    call near leaf
    jmp near done
c408:
    call setup
    call arm
    lfs edi, [cs:fptr]
    mov ecx, [fs:ebx + 0x1000]
    jmp near done
c409:
    call setup
    call arm
    lfs edi, [cs:fptr]
    int 0x40
    jmp near done
c410:
    call setup
    call arm
    lfs edi, [cs:fptr]
    mov dword [fs:ebx + 0x7D], 7
    jmp near donew
c411:
    call setup
    call arm
    lfs edi, [cs:fptr]
    jz short $ + 2
    jmp near done
c412:
    call setup
    call arm
    o16 mov es, ax
    mov ecx, [es:ebx]
    jmp near done
c413:
    call setup
    call arm
    o16 mov es, ax
    mov ecx, [es:ebx + 0x7D]
    jmp near done
c414:
    call setup
    call arm
    o16 mov es, ax
    mov cl, [es:ebx + 0x7F]
    jmp near done
c415:
    call setup
    call arm
    o16 mov es, ax
    mov [es:ebx], edx
    jmp near donew
c416:
    call setup
    call arm
    o16 mov es, ax
    add [es:ebx + 8], edx
    jmp near donew
c417:
    call setup
    call arm
    o16 mov es, ax
    push es
    jmp near done
c418:
    call setup
    call arm
    o16 mov es, ax
    mov ecx, es
    jmp near done
c419:
    call setup
    call arm
    o16 mov es, ax
    mov es, dx
    jmp near done
c420:
    call setup
    call arm
    o16 mov es, ax
    inc ecx
    jmp near done
c421:
    call setup
    call arm
    o16 mov es, ax
    cmp [es:ebx + 12], edx
    jmp near done
c422:
    call setup
    call arm
    o16 mov es, ax
    push dword [cs:selx]
    pop es
    jmp near done
c423:
    call setup
    call arm
    o16 mov es, ax
    fld dword [es:ebx + 4]
    fstp st0
    jmp near done
c424:
    call setup
    call arm
    o16 mov es, ax
    es lodsd
    jmp near done
c425:
    call setup
    call arm
    o16 mov es, ax
    les esi, [cs:fptx]
    jmp near done
c426:
    call setup
    call arm
    o16 mov es, ax
    mov ecx, eax
    jmp near done
c427:
    call setup
    call arm
    o16 mov es, ax
    ud2
    jmp near done
c428:
    call setup
    call arm
    o16 mov es, ax
    jmp short $ + 2
    jmp near done
c429:
    call setup
    call arm
    o16 mov es, ax
    push dword [es:ebx + 4]
    jmp near done
c430:
    call setup
    call arm
    o16 mov es, ax
    mov [es:ebx + 0x34], es
    jmp near donew
c431:
    call setup
    call arm
    o16 mov es, ax
    call near leaf
    jmp near done
c432:
    call setup
    call arm
    o16 mov es, ax
    mov ecx, [es:ebx + 0x1000]
    jmp near done
c433:
    call setup
    call arm
    o16 mov es, ax
    int 0x40
    jmp near done
c434:
    call setup
    call arm
    o16 mov es, ax
    mov dword [es:ebx + 0x7D], 7
    jmp near donew
c435:
    call setup
    call arm
    o16 mov es, ax
    jz short $ + 2
    jmp near done
c436:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    mov ecx, [gs:ebx]
    jmp near done
c437:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    mov ecx, [gs:ebx + 0x7D]
    jmp near done
c438:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    mov cl, [gs:ebx + 0x7F]
    jmp near done
c439:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    mov [gs:ebx], edx
    jmp near donew
c440:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    add [gs:ebx + 8], edx
    jmp near donew
c441:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    push gs
    jmp near done
c442:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    mov ecx, gs
    jmp near done
c443:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    mov gs, dx
    jmp near done
c444:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    inc ecx
    jmp near done
c445:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    cmp [gs:ebx + 12], edx
    jmp near done
c446:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    push dword [cs:selx]
    pop gs
    jmp near done
c447:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    fld dword [gs:ebx + 4]
    fstp st0
    jmp near done
c448:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    gs lodsd
    jmp near done
c449:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    lgs esi, [cs:fptx]
    jmp near done
c450:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    mov ecx, eax
    jmp near done
c451:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    ud2
    jmp near done
c452:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    jmp short $ + 2
    jmp near done
c453:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    push dword [gs:ebx + 4]
    jmp near done
c454:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    mov [gs:ebx + 0x34], gs
    jmp near donew
c455:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    call near leaf
    jmp near done
c456:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    mov ecx, [gs:ebx + 0x1000]
    jmp near done
c457:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    int 0x40
    jmp near done
c458:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    mov dword [gs:ebx + 0x7D], 7
    jmp near donew
c459:
    call setup
    push word [cs:selw]
    call arm
    o16 pop gs
    jz short $ + 2
    jmp near done
c460:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    mov ecx, [ds:ebx]
    jmp near done
c461:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    mov ecx, [ds:ebx + 0x7D]
    jmp near done
c462:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    mov cl, [ds:ebx + 0x7F]
    jmp near done
c463:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    mov [ds:ebx], edx
    jmp near donew
c464:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    add [ds:ebx + 8], edx
    jmp near donew
c465:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    push ds
    jmp near done
c466:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    mov ecx, ds
    jmp near done
c467:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    mov ds, dx
    jmp near done
c468:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    inc ecx
    jmp near done
c469:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    cmp [ds:ebx + 12], edx
    jmp near done
c470:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    push dword [cs:selx]
    pop ds
    jmp near done
c471:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    fld dword [ds:ebx + 4]
    fstp st0
    jmp near done
c472:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    ds lodsd
    jmp near done
c473:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    lds esi, [cs:fptx]
    jmp near done
c474:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    mov ecx, eax
    jmp near done
c475:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    ud2
    jmp near done
c476:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    jmp short $ + 2
    jmp near done
c477:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    push dword [ds:ebx + 4]
    jmp near done
c478:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    mov [ds:ebx + 0x34], ds
    jmp near donew
c479:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    call near leaf
    jmp near done
c480:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    mov ecx, [ds:ebx + 0x1000]
    jmp near done
c481:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    int 0x40
    jmp near done
c482:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    mov dword [ds:ebx + 0x7D], 7
    jmp near donew
c483:
    call setup
    call arm
    o16 lds di, [cs:fptr2]
    jz short $ + 2
    jmp near done
c484:
    call setup
    call arm
    mov ss, ax
    mov ecx, [ss:ebx]
    jmp near done
c485:
    call setup
    call arm
    mov ss, ax
    mov ecx, [ss:ebx + 0x7D]
    jmp near done
c486:
    call setup
    call arm
    mov ss, ax
    mov cl, [ss:ebx + 0x7F]
    jmp near done
c487:
    call setup
    call arm
    mov ss, ax
    mov [ss:ebx], edx
    jmp near donew
c488:
    call setup
    call arm
    mov ss, ax
    add [ss:ebx + 8], edx
    jmp near donew
c489:
    call setup
    call arm
    mov ss, ax
    push ss
    jmp near done
c490:
    call setup
    call arm
    mov ss, ax
    mov ecx, ss
    jmp near done
c491:
    call setup
    call arm
    mov ss, ax
    mov ss, dx
    jmp near done
c492:
    call setup
    call arm
    mov ss, ax
    inc ecx
    jmp near done
c493:
    call setup
    call arm
    mov ss, ax
    cmp [ss:ebx + 12], edx
    jmp near done
c494:
    call setup
    call arm
    mov ss, ax
    push dword [cs:selx]
    pop ss
    jmp near done
c495:
    call setup
    call arm
    mov ss, ax
    fld dword [ss:ebx + 4]
    fstp st0
    jmp near done
c496:
    call setup
    call arm
    mov ss, ax
    ss lodsd
    jmp near done
c497:
    call setup
    call arm
    mov ss, ax
    lss esi, [cs:fptx]
    jmp near done
c498:
    call setup
    call arm
    mov ss, ax
    mov ecx, eax
    jmp near done
c499:
    call setup
    call arm
    mov ss, ax
    ud2
    jmp near done
c500:
    call setup
    call arm
    mov ss, ax
    jmp short $ + 2
    jmp near done
c501:
    call setup
    call arm
    mov ss, ax
    push dword [ss:ebx + 4]
    jmp near done
c502:
    call setup
    call arm
    mov ss, ax
    mov [ss:ebx + 0x34], ss
    jmp near donew
c503:
    call setup
    call arm
    mov ss, ax
    call near leaf
    jmp near done
c504:
    call setup
    call arm
    mov ss, ax
    mov ecx, [ss:ebx + 0x1000]
    jmp near done
c505:
    call setup
    call arm
    mov ss, ax
    int 0x40
    jmp near done
c506:
    call setup
    call arm
    mov ss, ax
    mov dword [ss:ebx + 0x7D], 7
    jmp near donew
c507:
    call setup
    call arm
    mov ss, ax
    jz short $ + 2
    jmp near done
c508:
    call setup
    call arm
    mov ss, ax
    movzx ecx, word [ss:ebx + 0x1F]
    jmp near done
c509:
    call setup
    call arm
    mov ss, ax
    movsx ecx, byte [ss:ebx + 3]
    jmp near done
c510:
    call setup
    call arm
    mov ss, ax
    mov [ss:ebx + 0x7E], dx
    jmp near donew
c511:
    call setup
    call arm
    mov ss, ax
    mov byte [ss:ebx + 5], 0x5A
    jmp near donew
c512:
    call setup
    call arm
    mov ss, ax
    add ecx, [ss:ebx + 8]
    jmp near done
c513:
    call setup
    call arm
    mov ss, ax
    xor byte [ss:ebx + 0x7F], 0x11
    jmp near donew
c514:
    call setup
    call arm
    mov ss, ax
    inc word [ss:ebx + 0x7F]
    jmp near donew
c515:
    call setup
    call arm
    mov ss, ax
    mov cx, ss
    jmp near done
c516:
    call setup
    call arm
    mov ss, ax
    pop dword [ss:ebx + 16]
    jmp near donew
c517:
    call setup
    call arm
    mov ss, ax
    nop
    jmp near done
c518:
    call setup
    call arm
    mov ss, ax
    lea ecx, [ss:ebx + 4]
    jmp near done
c519:
    call setup
    call arm
    mov ss, ax
    ss movsb
    jmp near donew
c520:
    call setup
    call arm
    mov ss, ax
    ss cmpsb
    jmp near done
c521:
    call setup
    call arm
    mov ss, ax
    stosd
    jmp near donew
c522:
    call setup
    call arm
    mov ss, ax
    scasb
    jmp near done
c523:
    call setup
    call arm
    mov ss, ax
    ss xlatb
    jmp near done
c524:
    call setup
    call arm
    mov ss, ax
    movsd
    jmp near donew
c525:
    call setup
    call arm
    mov ss, ax
    rep stosb
    jmp near donew
c526:
    call setup
    call arm
    mov ss, ax
    rep movsd
    jmp near donew
c527:
    call setup
    call arm
    mov ss, ax
    fild word [ss:ebx + 0x7F]
    fnclex
    ffree st0
    fincstp
    jmp near done
c528:
    call setup
    call arm
    mov ss, ax
    fnstcw [ss:ebx + 6]
    jmp near donew
c529:
    call setup
    call arm
    mov ss, ax
    fst qword [ss:ebx + 0x70]
    fnclex
    jmp near donew
c530:
    call setup
    call arm
    mov ss, ax
    les ecx, [ss:ebx + 0x20]
    jmp near done
c531:
    call setup
    call arm
    mov ss, ax
    lar ecx, eax
    jmp near done
c532:
    call setup
    call arm
    mov ss, ax
    lsl ecx, eax
    jmp near done
c533:
    call setup
    call arm
    mov ss, ax
    verr ax
    jmp near done
c534:
    call setup
    call arm
    mov ss, ax
    verw ax
    jmp near done
c535:
    call setup
    call arm
    mov ss, ax
    sgdt [ss:ebx + 0x30]
    jmp near donew
c536:
    call setup
    call arm
    mov ss, ax
    imul ecx, [ss:ebx + 4], 3
    jmp near done
c537:
    call setup
    call arm
    mov ss, ax
    bt dword [ss:ebx], 5
    jmp near done
c538:
    call setup
    call arm
    mov ss, ax
    bts dword [ss:ebx], 6
    jmp near donew
c539:
    call setup
    call arm
    mov ss, ax
    xchg [ss:ebx + 4], ecx
    jmp near donew
c540:
    call setup
    call arm
    mov ss, ax
    cmpxchg [ss:ebx + 4], ecx
    jmp near donew
c541:
    call setup
    call arm
    mov ss, ax
    xadd [ss:ebx + 4], ecx
    jmp near donew
c542:
    call setup
    call arm
    mov ss, ax
    shl dword [ss:ebx + 4], 3
    jmp near donew
c543:
    call setup
    call arm
    mov ss, ax
    test dword [ss:ebx + 4], 0x80
    jmp near done
c544:
    call setup
    call arm
    mov ss, ax
    jmp dword [ss:ebx + 0x28]
    jmp near done
c545:
    call setup
    call arm
    mov ss, ax
    call dword [ss:ebx + 0x2C]
    jmp near done
c546:
    call setup
    call arm
    mov ss, ax
    pushad
    popad
    jmp near done
c547:
    call setup
    call arm
    mov ss, ax
    pushfd
    popfd
    jmp near done
c548:
    call setup
    call arm
    mov ss, ax
    enter 8, 0
    leave
    jmp near done
c549:
    call setup
    call arm
    mov ss, ax
    bound ecx, [ss:ebx + 0x18]
    jmp near done
c550:
    call setup
    call arm
    mov ss, ax
    mov ecx, cr0
    jmp near done
c551:
    call setup
    call arm
    mov ss, ax
    cli
    sti
    jmp near done
c552:
    call setup
    call arm
    mov ss, ax
    cwde
    jmp near done
c553:
    call setup
    call arm
    mov ss, ax
    mov ecx, [ss:0xFFFFFFFE]
    jmp near done
c554:
    call setup
    call arm
    mov ss, ax
    mov esi, [ss:ebx + 0x40]
    mov ecx, [ss:esi]
    jmp near done
c555:
    call setup
    call arm
    mov ss, ax
    div byte [ss:ebx + 0x44]
    jmp near done
c556:
    call setup
    call arm
    mov ss, ax
    wait
    jmp near done
c557:
    call setup
    call arm
    mov ss, ax
    lock add dword [ss:ebx + 8], 1
    jmp near donew
c558:
    call setup
    call arm
    mov ss, ax
    bsf ecx, [ss:ebx]
    jmp near done
c559:
    call setup
    call arm
    mov ss, ax
    mov bx, ss
    mov ecx, ebx
    jmp near done
c560:
    call setup
    call arm
    mov ss, ax
    verr word [ss:ebx + 0x38]
    jmp near done
c561:
    call setup
    call arm
    mov ss, ax
    setc byte [ss:ebx + 9]
    jmp near donew
c562:
    call setup
    call arm
    mov ss, ax
    not dword [ss:ebx + 4]
    jmp near donew
c563:
    call setup
    call arm
    mov ss, [cs:selw]
    mov ecx, [ss:ebx]
    jmp near done
c564:
    call setup
    call arm
    mov ss, [cs:selw]
    mov ecx, [ss:ebx + 0x7D]
    jmp near done
c565:
    call setup
    call arm
    mov ss, [cs:selw]
    mov cl, [ss:ebx + 0x7F]
    jmp near done
c566:
    call setup
    call arm
    mov ss, [cs:selw]
    mov [ss:ebx], edx
    jmp near donew
c567:
    call setup
    call arm
    mov ss, [cs:selw]
    add [ss:ebx + 8], edx
    jmp near donew
c568:
    call setup
    call arm
    mov ss, [cs:selw]
    push ss
    jmp near done
c569:
    call setup
    call arm
    mov ss, [cs:selw]
    mov ecx, ss
    jmp near done
c570:
    call setup
    call arm
    mov ss, [cs:selw]
    mov ss, dx
    jmp near done
c571:
    call setup
    call arm
    mov ss, [cs:selw]
    inc ecx
    jmp near done
c572:
    call setup
    call arm
    mov ss, [cs:selw]
    cmp [ss:ebx + 12], edx
    jmp near done
c573:
    call setup
    call arm
    mov ss, [cs:selw]
    push dword [cs:selx]
    pop ss
    jmp near done
c574:
    call setup
    call arm
    mov ss, [cs:selw]
    fld dword [ss:ebx + 4]
    fstp st0
    jmp near done
c575:
    call setup
    call arm
    mov ss, [cs:selw]
    ss lodsd
    jmp near done
c576:
    call setup
    call arm
    mov ss, [cs:selw]
    lss esi, [cs:fptx]
    jmp near done
c577:
    call setup
    call arm
    mov ss, [cs:selw]
    mov ecx, eax
    jmp near done
c578:
    call setup
    call arm
    mov ss, [cs:selw]
    ud2
    jmp near done
c579:
    call setup
    call arm
    mov ss, [cs:selw]
    jmp short $ + 2
    jmp near done
c580:
    call setup
    call arm
    mov ss, [cs:selw]
    push dword [ss:ebx + 4]
    jmp near done
c581:
    call setup
    call arm
    mov ss, [cs:selw]
    mov [ss:ebx + 0x34], ss
    jmp near donew
c582:
    call setup
    call arm
    mov ss, [cs:selw]
    call near leaf
    jmp near done
c583:
    call setup
    call arm
    mov ss, [cs:selw]
    mov ecx, [ss:ebx + 0x1000]
    jmp near done
c584:
    call setup
    call arm
    mov ss, [cs:selw]
    int 0x40
    jmp near done
c585:
    call setup
    call arm
    mov ss, [cs:selw]
    mov dword [ss:ebx + 0x7D], 7
    jmp near donew
c586:
    call setup
    call arm
    mov ss, [cs:selw]
    jz short $ + 2
    jmp near done
c587:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    mov ecx, [ss:ebx]
    jmp near done
c588:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    mov ecx, [ss:ebx + 0x7D]
    jmp near done
c589:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    mov cl, [ss:ebx + 0x7F]
    jmp near done
c590:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    mov [ss:ebx], edx
    jmp near donew
c591:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    add [ss:ebx + 8], edx
    jmp near donew
c592:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    push ss
    jmp near done
c593:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    mov ecx, ss
    jmp near done
c594:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    mov ss, dx
    jmp near done
c595:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    inc ecx
    jmp near done
c596:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    cmp [ss:ebx + 12], edx
    jmp near done
c597:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    push dword [cs:selx]
    pop ss
    jmp near done
c598:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    fld dword [ss:ebx + 4]
    fstp st0
    jmp near done
c599:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    ss lodsd
    jmp near done
c600:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    lss esi, [cs:fptx]
    jmp near done
c601:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    mov ecx, eax
    jmp near done
c602:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    ud2
    jmp near done
c603:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    jmp short $ + 2
    jmp near done
c604:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    push dword [ss:ebx + 4]
    jmp near done
c605:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    mov [ss:ebx + 0x34], ss
    jmp near donew
c606:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    call near leaf
    jmp near done
c607:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    mov ecx, [ss:ebx + 0x1000]
    jmp near done
c608:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    int 0x40
    jmp near done
c609:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    mov dword [ss:ebx + 0x7D], 7
    jmp near donew
c610:
    call setup
    push dword [cs:selw]
    call arm
    pop ss
    jz short $ + 2
    jmp near done
c611:
    call setup
    call arm
    lss edi, [cs:fptr]
    mov ecx, [ss:ebx]
    jmp near done
c612:
    call setup
    call arm
    lss edi, [cs:fptr]
    mov ecx, [ss:ebx + 0x7D]
    jmp near done
c613:
    call setup
    call arm
    lss edi, [cs:fptr]
    mov cl, [ss:ebx + 0x7F]
    jmp near done
c614:
    call setup
    call arm
    lss edi, [cs:fptr]
    mov [ss:ebx], edx
    jmp near donew
c615:
    call setup
    call arm
    lss edi, [cs:fptr]
    add [ss:ebx + 8], edx
    jmp near donew
c616:
    call setup
    call arm
    lss edi, [cs:fptr]
    push ss
    jmp near done
c617:
    call setup
    call arm
    lss edi, [cs:fptr]
    mov ecx, ss
    jmp near done
c618:
    call setup
    call arm
    lss edi, [cs:fptr]
    mov ss, dx
    jmp near done
c619:
    call setup
    call arm
    lss edi, [cs:fptr]
    inc ecx
    jmp near done
c620:
    call setup
    call arm
    lss edi, [cs:fptr]
    cmp [ss:ebx + 12], edx
    jmp near done
c621:
    call setup
    call arm
    lss edi, [cs:fptr]
    push dword [cs:selx]
    pop ss
    jmp near done
c622:
    call setup
    call arm
    lss edi, [cs:fptr]
    fld dword [ss:ebx + 4]
    fstp st0
    jmp near done
c623:
    call setup
    call arm
    lss edi, [cs:fptr]
    ss lodsd
    jmp near done
c624:
    call setup
    call arm
    lss edi, [cs:fptr]
    lss esi, [cs:fptx]
    jmp near done
c625:
    call setup
    call arm
    lss edi, [cs:fptr]
    mov ecx, eax
    jmp near done
c626:
    call setup
    call arm
    lss edi, [cs:fptr]
    ud2
    jmp near done
c627:
    call setup
    call arm
    lss edi, [cs:fptr]
    jmp short $ + 2
    jmp near done
c628:
    call setup
    call arm
    lss edi, [cs:fptr]
    push dword [ss:ebx + 4]
    jmp near done
c629:
    call setup
    call arm
    lss edi, [cs:fptr]
    mov [ss:ebx + 0x34], ss
    jmp near donew
c630:
    call setup
    call arm
    lss edi, [cs:fptr]
    call near leaf
    jmp near done
c631:
    call setup
    call arm
    lss edi, [cs:fptr]
    mov ecx, [ss:ebx + 0x1000]
    jmp near done
c632:
    call setup
    call arm
    lss edi, [cs:fptr]
    int 0x40
    jmp near done
c633:
    call setup
    call arm
    lss edi, [cs:fptr]
    mov dword [ss:ebx + 0x7D], 7
    jmp near donew
c634:
    call setup
    call arm
    lss edi, [cs:fptr]
    jz short $ + 2
    jmp near done
