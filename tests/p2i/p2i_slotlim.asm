; p2i_slotlim: loads and arithmetic, then an instruction beyond the code segment's limit: the flags in the fault's frame (slotlim, clwait). The words
; demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in cases b2 1a3 1bd 1e8 1f6 (hexadecimal): the write bit of a read-modify-
; write's page fault, and CR2 of a frame or a descriptor, which a 486 may give otherwise.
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
VCASE equ V + 24
VMOVS equ V + 28
G2    equ 0x24000
I2    equ 0x26000
TS    equ 0x27000
DP    equ 0x50000
DP2   equ 0x51000
PQQ    equ 0x52000
PZZ    equ 0x53000
FP    equ 0x40000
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
    mov eax, [ebp + 32]
    shl eax, 16
    mov ax, [ebp + 36]
    or eax, 0xE0000000
    out DATA_PORT, eax
    mov eax, [ebp + 40]
    out DATA_PORT, eax
    cmp dword [ebp + 32], 14
    jne .n14
    mov eax, cr2
    out DATA_PORT, eax
.n14:
%assign K 0
%rep 8
 %if K != 3
    mov eax, [ebp + K * 4]
    out DATA_PORT, eax
 %endif
 %assign K K + 1
%endrep
    mov eax, [ebp + 48]
    and eax, 0x4FD5
    out DATA_PORT, eax
    mov eax, [ebp + 52]
    out DATA_PORT, eax
    mov eax, [ebp - 4]
    shl eax, 16
    mov ax, [ebp - 8]
    out DATA_PORT, eax
    cmp dword [ebp + 32], 14
    jne done
    dec dword [VCNT]
    js done
    mov eax, cr2
    mov ecx, eax
    shr ecx, 12
    mov edx, ecx
    shl edx, 12
    or edx, 0x67
    mov [PTAB + ecx * 4], edx
    invlpg [eax]
    pop es
    pop ds
    popad
    add esp, 8
    iretd
done:
%assign P 0x50
%rep 4
    mov dword [PTAB + P * 4], (P << 12) | 7
 %assign P P + 1
%endrep
    mov eax, cr3
    mov cr3, eax
    fnstenv [0x23800]
    fnclex
    mov eax, [0x23800]
    shl eax, 16
    mov ax, [0x23804]
    out DATA_PORT, eax
    movzx eax, word [0x23808]
    out DATA_PORT, eax
    xor eax, eax
    mov esi, DP + 0xE0
    mov ecx, 40
    call hash
    mov esi, DP + 0xFC0
    mov ecx, 36
    call hash
    mov esi, PQQ
    mov ecx, 24
    call hash
    mov esi, PZZ
    mov ecx, 8
    call hash
    xor eax, [0x23900]
    out DATA_PORT, eax
    jmp near next
hash:
    rol eax, 5
    xor eax, [esi]
    add esi, 4
    dec ecx
    jnz hash
    ret
fill:
    mov [edi], eax
    inc eax
    add edi, 4
    dec ecx
    jnz fill
    ret
cpy: mov esi, [edx + ecx * 8]            ; string ECX of the table EDX to EDI
    mov ecx, [edx + ecx * 8 + 4]
    rep movsb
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
    lidt [cs:lv_id]
    mov eax, cr0
    or eax, 0x10020
    and eax, ~0xE
    mov cr0, eax
    mov dword [VCASE], 0
nextc:
    inc dword [VCASE]
    mov eax, [VCASE]
    or eax, 0xCA000000
    out DATA_PORT, eax
    mov esp, 0x38000
    mov dword [VCNT], 6
    mov ebx, [VCASE]
    lea ebx, [CODE_BASE + ctab + ebx * 8 - 8]  ; Z, A, B, k, state, B's page, Z's page, 0
    mov eax, 0x00050041
    mov edi, DP + 0xE0
    mov ecx, 40
    call fill
    mov edi, DP + 0xFC0
    mov ecx, 36
    call fill
    mov edi, PQQ
    mov ecx, 24
    call fill
    mov edi, PZZ
    mov ecx, 8
    call fill
    mov [0x23900], eax
    ; the fragment
    mov edi, FP + 0x100
    movzx ecx, byte [ebx]
    mov edx, CODE_BASE + ztab
    call cpy
    movzx ecx, byte [ebx + 1]
    mov edx, CODE_BASE + atab
    call cpy
    push edi
    movzx ecx, byte [ebx + 2]
    mov edx, CODE_BASE + btab
    call cpy
    mov eax, 0x90909090
    mov ecx, 12
    rep stosd
    mov dword [edi], 0x000049CD
    pop edi
    movzx eax, byte [ebx + 3]            ; the limit: k bytes of B; 80h: far behind
    test al, al
    js .far
    lea eax, [edi + eax - FP - 1]
    jmp short .lim
.far: mov eax, 0xFFF
.lim: mov word [G2 + 0x38], ax
    ; the pages
    movzx ebp, byte [ebx + 4]
    shl ebp, 4
    add ebp, CODE_BASE + stab
    movzx eax, byte [ebp + 8]
    or eax, DP
    mov [PTAB + 0x50 * 4], eax
    movzx eax, byte [ebp + 9]
    or eax, DP2
    mov [PTAB + 0x51 * 4], eax
    movzx eax, byte [ebx + 5]
    and al, 7
    or eax, PQQ
    mov [PTAB + 0x52 * 4], eax
    movzx eax, byte [ebx + 6]
    or eax, PZZ
    mov [PTAB + 0x53 * 4], eax
    mov eax, cr3
    mov cr3, eax
    mov al, [ebp + 10]                   ; 1: the lines cached, 2: not (but the TLB has the page), 4: neither touched
    test al, 1
    jz .n1
    mov ecx, [ebp]
    mov ecx, [ecx]
    mov ecx, [DP + 0x140]
.n1: test al, 2
    jz .n2
    wbinvd
    mov ecx, [DP + 0x800]
.n2: test byte [ebx + 5], 8
    jz .n3
    mov ecx, [PQQ + 0x20]
.n3: fninit
    fld1
    fldpi
    mov edx, [ebx + 4]                   ; (states)
    movzx eax, word [ebp + 12]
    push eax                             ; SS
    push dword [ebp]                     ; ESP
    push dword 0x203
    push dword 0x3B
    push dword 0x100
    mov esi, [ebp]
    movzx eax, word [ebp + 14]
    mov ds, ax
    mov ebp, esi
    mov eax, 0x2B
    mov es, ax
    mov ebx, PZZ + 4
    mov edi, PQQ + 0x20
    mov ecx, 0x11
    mov edx, 0x22000000
    mov eax, 0x33
    iretd
next:
    mov esp, 0x38000
    cmp dword [VCASE], NCASE
    jb near nextc
    jmp near lv_end
align 4
stab:   ; A's address, the entries' low bits of DP and DP2, what is touched, SS, DS
%macro ST 6
    dd %1, 0
    db %2, %3, %4, 0
    dw %5, %6
%endmacro
    ST DP + 0x104, 7, 7, 1, 0x2B, 0x2B
    ST DP + 0x104, 7, 7, 2, 0x2B, 0x2B
    ST DP + 0x104, 7, 7, 4, 0x2B, 0x2B
    ST DP + 0x104, 6, 7, 4, 0x2B, 0x2B
    ST DP2 + 4,    7, 7, 4, 0x33, 0x33
    ST DP + 0xFFE, 7, 7, 4, 0x2B, 0x2B
    ST DP + 0xFFE, 7, 6, 4, 0x2B, 0x2B
    ST DP + 0x10E, 7, 7, 2, 0x2B, 0x2B
    ST DP + 0xFFE, 6, 7, 4, 0x2B, 0x2B
    ST DP + 0xFFE, 7, 7, 2, 0x33, 0x33
    ST DP + 0x106, 7, 7, 2, 0x2B, 0x2B
    ST DP2 + 4,    7, 7, 2, 0x33, 0x33
align 8
lv_gdt:
    dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10
    DESC TS, 0x67, 0x89, 0x0                ; 18
    DESC 0, 0xFFFFF, 0xFB, 0xC              ; 20 code, level 3
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 28 data, level 3
    DESC 0, 0x50, 0xF3, 0xC                 ; 30 data, level 3, ends with the page DP
    DESC FP, 0xFFF, 0xFB, 0x4               ; 38 code, level 3, the limit is set
lv_gdte:
lv_gd: dw lv_gdte - lv_gdt - 1
    dd G2
lv_id: dw 0x4A * 8 - 1
    dd I2

zs0: 
ze0:
zs1: imul eax, eax, 1
    imul eax, eax, 1
    cmp eax, 0x12
ze1:
zs2: nop
    nop
    nop
    nop
    imul eax, eax, 1
    cmp eax, 0x12
ze2:
zs3: imul eax, eax, 1
    imul eax, eax, 1
    cmp eax, 0x12
    mov [0x23900], eax
ze3:
zs4: imul eax, eax, 1
    imul eax, eax, 1
    cmp eax, 0x12
    mov [ebx], eax
ze4:
zs5: imul eax, eax, 1
    imul eax, eax, 1
    cmp eax, 0x12
    add [ebx], eax
ze5:
zs6: imul eax, eax, 1
    imul eax, eax, 1
    cmp eax, 0x12
    mov [ebx], al
    mov [ebx + 1], ah
ze6:
zs7: imul eax, eax, 1
    imul eax, eax, 1
    cmp eax, 0x12
    mov eax, [ebx]
ze7:
zs8: imul eax, eax, 1
    imul eax, eax, 1
    cmp eax, 0x12
    mov eax, [0x23900]
ze8:
zs9: imul eax, eax, 1
    imul eax, eax, 1
    cmp eax, 0x12
    fst dword [ebx]
ze9:
zs10: imul eax, eax, 1
    imul eax, eax, 1
    cmp eax, 0x12
    fild dword [0x23900]
ze10:
zs11: imul eax, eax, 1
    imul eax, eax, 1
    cmp eax, 0x12
    jmp short $ + 2
ze11:
align 4
ztab:
    dd CODE_BASE + zs0, ze0 - zs0
    dd CODE_BASE + zs1, ze1 - zs1
    dd CODE_BASE + zs2, ze2 - zs2
    dd CODE_BASE + zs3, ze3 - zs3
    dd CODE_BASE + zs4, ze4 - zs4
    dd CODE_BASE + zs5, ze5 - zs5
    dd CODE_BASE + zs6, ze6 - zs6
    dd CODE_BASE + zs7, ze7 - zs7
    dd CODE_BASE + zs8, ze8 - zs8
    dd CODE_BASE + zs9, ze9 - zs9
    dd CODE_BASE + zs10, ze10 - zs10
    dd CODE_BASE + zs11, ze11 - zs11
as0: mov ecx, [esi]
ae0:
as1: mov cx, [esi]
ae1:
as2: mov cl, [esi]
ae2:
as3: mov ch, [esi]
ae3:
as4: movzx ecx, byte [esi]
ae4:
as5: movsx ecx, word [esi]
ae5:
as6: add ecx, [esi]
ae6:
as7: cmp ecx, [esi]
ae7:
as8: cmp dword [esi], 5
ae8:
as9: test [esi], ecx
ae9:
as10: and ecx, [esi]
ae10:
as11: pop ecx
ae11:
as12: mov ecx, [esp]
ae12:
as13: mov ecx, [ebp]
ae13:
as14: lodsd
ae14:
as15: fld dword [esi]
ae15:
as16: fadd dword [esi]
ae16:
as17: fld qword [esi]
ae17:
as18: add ecx, [esi]
ae18:
as19: mov ecx, [esi]
    mov edx, [esi + 0x40]
ae19:
as20: mov ecx, [esi]
    mov edx, [esi + 4]
ae20:
as21: pop ecx
    pop edx
ae21:
as22: sbb ecx, [esi]
ae22:
as23: mov ebp, [esi]
ae23:
as24: mov esp, [esi]
ae24:
as25: xor cl, [esi]
ae25:
as26: mov ecx, [esi]
ae26:
as27: mov ecx, [esi]
ae27:
as28: mov ecx, [esi]
ae28:
as29: pop ecx
ae29:
as30: add ecx, [esi]
ae30:
as31: mov ecx, [ebp]
ae31:
align 4
atab:
    dd CODE_BASE + as0, ae0 - as0
    dd CODE_BASE + as1, ae1 - as1
    dd CODE_BASE + as2, ae2 - as2
    dd CODE_BASE + as3, ae3 - as3
    dd CODE_BASE + as4, ae4 - as4
    dd CODE_BASE + as5, ae5 - as5
    dd CODE_BASE + as6, ae6 - as6
    dd CODE_BASE + as7, ae7 - as7
    dd CODE_BASE + as8, ae8 - as8
    dd CODE_BASE + as9, ae9 - as9
    dd CODE_BASE + as10, ae10 - as10
    dd CODE_BASE + as11, ae11 - as11
    dd CODE_BASE + as12, ae12 - as12
    dd CODE_BASE + as13, ae13 - as13
    dd CODE_BASE + as14, ae14 - as14
    dd CODE_BASE + as15, ae15 - as15
    dd CODE_BASE + as16, ae16 - as16
    dd CODE_BASE + as17, ae17 - as17
    dd CODE_BASE + as18, ae18 - as18
    dd CODE_BASE + as19, ae19 - as19
    dd CODE_BASE + as20, ae20 - as20
    dd CODE_BASE + as21, ae21 - as21
    dd CODE_BASE + as22, ae22 - as22
    dd CODE_BASE + as23, ae23 - as23
    dd CODE_BASE + as24, ae24 - as24
    dd CODE_BASE + as25, ae25 - as25
    dd CODE_BASE + as26, ae26 - as26
    dd CODE_BASE + as27, ae27 - as27
    dd CODE_BASE + as28, ae28 - as28
    dd CODE_BASE + as29, ae29 - as29
    dd CODE_BASE + as30, ae30 - as30
    dd CODE_BASE + as31, ae31 - as31
bs0: mov edx, [edi]
be0:
bs1: mov edx, [ecx]
be1:
bs2: pop edx
be2:
bs3: pop dword [edi]
be3:
bs4: push edx
be4:
bs5: pop ebx
be5:
bs6: pop esi
be6:
bs7: inc edx
be7:
bs8: add edx, ecx
be8:
bs9: mov [edi], edx
be9:
bs10: add [edi], edx
be10:
bs11: lodsd
be11:
bs12: fld dword [edi]
be12:
bs13: fld1
be13:
bs14: fst dword [edi]
be14:
bs15: jmp short $ + 0x20
be15:
bs16: call $ + 0x20
be16:
bs17: jz near $ + 0x20
be17:
bs18: jnz short $ + 0x20
be18:
bs19: movzx edx, byte [edi]
be19:
bs20: cmp edx, [edi]
be20:
bs21: add edx, [edi]
be21:
bs22: leave
be22:
bs23: enter 4, 0
be23:
bs24: xchg edx, [edi]
be24:
bs25: ud2
be25:
bs26: int3
be26:
bs27: int 0x49
be27:
bs28: hlt
be28:
bs29: nop
be29:
bs30: cli
be30:
bs31: aam 0
be31:
bs32: mov ds, [edi]
be32:
bs33: popfd
be33:
bs34: iretd
be34:
bs35: rep movsd
be35:
bs36: mov eax, [edi]
be36:
bs37: mov esp, [edi]
be37:
bs38: pop ecx
be38:
bs39: pop esp
be39:
bs40: mov dl, [edi + 0x1234]
be40:
bs41: mov edx, [edi]
be41:
bs42: mov edx, [edi]
be42:
bs43: pop edx
be43:
bs44: pop edx
be44:
bs45: pop ebx
be45:
bs46: jmp [edi]
be46:
bs47: call [edi]
be47:
bs48: push dword [edi]
be48:
bs49: pop bp
be49:
bs50: bswap edx
be50:
bs51: lar edx, ecx
be51:
bs52: fwait
be52:
bs53: fild qword [edi]
be53:
bs54: inc dword [edi]
be54:
bs55: cmp dword [edi], 7
be55:
bs56: test edx, [edi]
be56:
bs57: mov dx, [edi]
be57:
bs58: loop $ + 0x20
be58:
bs59: db 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x8B, 0x17
be59:
bs60: db 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x5A
be60:
align 4
btab:
    dd CODE_BASE + bs0, be0 - bs0
    dd CODE_BASE + bs1, be1 - bs1
    dd CODE_BASE + bs2, be2 - bs2
    dd CODE_BASE + bs3, be3 - bs3
    dd CODE_BASE + bs4, be4 - bs4
    dd CODE_BASE + bs5, be5 - bs5
    dd CODE_BASE + bs6, be6 - bs6
    dd CODE_BASE + bs7, be7 - bs7
    dd CODE_BASE + bs8, be8 - bs8
    dd CODE_BASE + bs9, be9 - bs9
    dd CODE_BASE + bs10, be10 - bs10
    dd CODE_BASE + bs11, be11 - bs11
    dd CODE_BASE + bs12, be12 - bs12
    dd CODE_BASE + bs13, be13 - bs13
    dd CODE_BASE + bs14, be14 - bs14
    dd CODE_BASE + bs15, be15 - bs15
    dd CODE_BASE + bs16, be16 - bs16
    dd CODE_BASE + bs17, be17 - bs17
    dd CODE_BASE + bs18, be18 - bs18
    dd CODE_BASE + bs19, be19 - bs19
    dd CODE_BASE + bs20, be20 - bs20
    dd CODE_BASE + bs21, be21 - bs21
    dd CODE_BASE + bs22, be22 - bs22
    dd CODE_BASE + bs23, be23 - bs23
    dd CODE_BASE + bs24, be24 - bs24
    dd CODE_BASE + bs25, be25 - bs25
    dd CODE_BASE + bs26, be26 - bs26
    dd CODE_BASE + bs27, be27 - bs27
    dd CODE_BASE + bs28, be28 - bs28
    dd CODE_BASE + bs29, be29 - bs29
    dd CODE_BASE + bs30, be30 - bs30
    dd CODE_BASE + bs31, be31 - bs31
    dd CODE_BASE + bs32, be32 - bs32
    dd CODE_BASE + bs33, be33 - bs33
    dd CODE_BASE + bs34, be34 - bs34
    dd CODE_BASE + bs35, be35 - bs35
    dd CODE_BASE + bs36, be36 - bs36
    dd CODE_BASE + bs37, be37 - bs37
    dd CODE_BASE + bs38, be38 - bs38
    dd CODE_BASE + bs39, be39 - bs39
    dd CODE_BASE + bs40, be40 - bs40
    dd CODE_BASE + bs41, be41 - bs41
    dd CODE_BASE + bs42, be42 - bs42
    dd CODE_BASE + bs43, be43 - bs43
    dd CODE_BASE + bs44, be44 - bs44
    dd CODE_BASE + bs45, be45 - bs45
    dd CODE_BASE + bs46, be46 - bs46
    dd CODE_BASE + bs47, be47 - bs47
    dd CODE_BASE + bs48, be48 - bs48
    dd CODE_BASE + bs49, be49 - bs49
    dd CODE_BASE + bs50, be50 - bs50
    dd CODE_BASE + bs51, be51 - bs51
    dd CODE_BASE + bs52, be52 - bs52
    dd CODE_BASE + bs53, be53 - bs53
    dd CODE_BASE + bs54, be54 - bs54
    dd CODE_BASE + bs55, be55 - bs55
    dd CODE_BASE + bs56, be56 - bs56
    dd CODE_BASE + bs57, be57 - bs57
    dd CODE_BASE + bs58, be58 - bs58
    dd CODE_BASE + bs59, be59 - bs59
    dd CODE_BASE + bs60, be60 - bs60
ctab:
    db 6, 26, 15, (0 % (be15 - bs15)), 3, 15, 7, 0    ; 
    db 10, 29, 35, (0 % (be35 - bs35)), 7, 6, 5, 0    ; 
    db 2, 9, 39, (2 % (be39 - bs39)), 7, 6, 6, 0    ; 
    db 7, 23, 3, (0 % (be3 - bs3)), 1, 15, 5, 0    ; 
    db 1, 21, 7, (5 % (be7 - bs7)), 3, 15, 7, 0    ; 
    db 9, 15, 30, (5 % (be30 - bs30)), 3, 15, 5, 0    ; 
    db 9, 22, 41, (0 % (be41 - bs41)), 2, 15, 6, 0    ; 
    db 1, 26, 58, (0 % (be58 - bs58)), 1, 15, 6, 0    ; 
    db 4, 29, 43, (2 % (be43 - bs43)), 7, 7, 7, 0    ; 
    db 0, 19, 48, (6 % (be48 - bs48)), 1, 6, 6, 0    ; 
    db 1, 10, 7, (0 % (be7 - bs7)), 0, 6, 7, 0    ; 
    db 1, 23, 45, (1 % (be45 - bs45)), 1, 7, 7, 0    ; 
    db 5, 15, 59, 0x80, 5, 7, 5, 0    ; 
    db 11, 23, 9, (1 % (be9 - bs9)), 3, 15, 7, 0    ; 
    db 0, 13, 6, (0 % (be6 - bs6)), 2, 15, 7, 0    ; 
    db 4, 1, 56, (2 % (be56 - bs56)), 7, 6, 7, 0    ; 
    db 1, 9, 23, (0 % (be23 - bs23)), 0, 6, 7, 0    ; 
    db 1, 21, 59, 0x80, 7, 15, 6, 0    ; 
    db 1, 4, 31, (1 % (be31 - bs31)), 10, 15, 5, 0    ; 
    db 1, 16, 56, (2 % (be56 - bs56)), 0, 15, 5, 0    ; 
    db 2, 26, 57, (1 % (be57 - bs57)), 9, 6, 5, 0    ; 
    db 7, 22, 52, (1 % (be52 - bs52)), 6, 15, 5, 0    ; 
    db 8, 14, 16, (3 % (be16 - bs16)), 1, 15, 5, 0    ; 
    db 1, 26, 54, (1 % (be54 - bs54)), 7, 15, 6, 0    ; 
    db 2, 13, 40, (0 % (be40 - bs40)), 10, 7, 5, 0    ; 
    db 4, 20, 11, (0 % (be11 - bs11)), 3, 6, 5, 0    ; 
    db 1, 28, 51, (5 % (be51 - bs51)), 6, 7, 7, 0    ; 
    db 11, 25, 58, (0 % (be58 - bs58)), 0, 6, 7, 0    ; 
    db 9, 9, 3, (5 % (be3 - bs3)), 11, 7, 7, 0    ; 
    db 1, 16, 41, (0 % (be41 - bs41)), 11, 7, 7, 0    ; 
    db 1, 14, 11, (2 % (be11 - bs11)), 2, 7, 6, 0    ; 
    db 11, 1, 29, (6 % (be29 - bs29)), 2, 15, 7, 0    ; 
    db 5, 15, 46, (5 % (be46 - bs46)), 1, 7, 5, 0    ; 
    db 1, 3, 24, (2 % (be24 - bs24)), 10, 15, 7, 0    ; 
    db 7, 21, 55, (6 % (be55 - bs55)), 5, 7, 7, 0    ; 
    db 0, 23, 57, (1 % (be57 - bs57)), 6, 15, 7, 0    ; 
    db 1, 31, 9, (4 % (be9 - bs9)), 2, 7, 7, 0    ; 
    db 11, 15, 3, (3 % (be3 - bs3)), 8, 6, 6, 0    ; 
    db 4, 21, 57, (0 % (be57 - bs57)), 1, 15, 7, 0    ; 
    db 9, 4, 42, (3 % (be42 - bs42)), 1, 15, 7, 0    ; 
    db 10, 14, 30, (0 % (be30 - bs30)), 2, 6, 7, 0    ; 
    db 7, 12, 46, (3 % (be46 - bs46)), 1, 6, 7, 0    ; 
    db 1, 15, 51, (6 % (be51 - bs51)), 7, 7, 7, 0    ; 
    db 9, 8, 53, (0 % (be53 - bs53)), 5, 7, 6, 0    ; 
    db 6, 14, 15, (6 % (be15 - bs15)), 6, 15, 7, 0    ; 
    db 9, 29, 44, (6 % (be44 - bs44)), 6, 7, 7, 0    ; 
    db 0, 8, 4, (5 % (be4 - bs4)), 1, 15, 7, 0    ; 
    db 1, 4, 28, (4 % (be28 - bs28)), 1, 15, 7, 0    ; 
    db 6, 27, 44, (0 % (be44 - bs44)), 4, 15, 7, 0    ; 
    db 1, 23, 58, (0 % (be58 - bs58)), 4, 6, 5, 0    ; 
    db 4, 6, 24, (3 % (be24 - bs24)), 3, 15, 5, 0    ; 
    db 8, 29, 33, (2 % (be33 - bs33)), 6, 7, 5, 0    ; 
    db 1, 20, 21, (3 % (be21 - bs21)), 1, 15, 6, 0    ; 
    db 7, 6, 41, (3 % (be41 - bs41)), 0, 15, 7, 0    ; 
    db 1, 0, 46, (0 % (be46 - bs46)), 2, 7, 7, 0    ; 
    db 1, 19, 6, (3 % (be6 - bs6)), 3, 15, 5, 0    ; 
    db 1, 2, 9, (0 % (be9 - bs9)), 7, 15, 5, 0    ; 
    db 9, 22, 46, (2 % (be46 - bs46)), 4, 7, 7, 0    ; 
    db 1, 12, 8, (0 % (be8 - bs8)), 1, 15, 7, 0    ; 
    db 3, 10, 11, (1 % (be11 - bs11)), 8, 6, 5, 0    ; 
    db 0, 16, 4, (0 % (be4 - bs4)), 4, 15, 6, 0    ; 
    db 0, 13, 58, (1 % (be58 - bs58)), 2, 15, 7, 0    ; 
    db 1, 19, 0, (6 % (be0 - bs0)), 11, 15, 7, 0    ; 
    db 10, 17, 14, (1 % (be14 - bs14)), 2, 15, 7, 0    ; 
    db 2, 9, 26, (2 % (be26 - bs26)), 10, 6, 7, 0    ; 
    db 0, 24, 6, (0 % (be6 - bs6)), 3, 7, 7, 0    ; 
    db 8, 28, 13, (2 % (be13 - bs13)), 11, 6, 7, 0    ; 
    db 5, 7, 59, (1 % (be59 - bs59)), 0, 6, 5, 0    ; 
    db 5, 18, 54, (1 % (be54 - bs54)), 2, 15, 7, 0    ; 
    db 1, 26, 26, (3 % (be26 - bs26)), 11, 15, 6, 0    ; 
    db 1, 23, 14, (3 % (be14 - bs14)), 3, 15, 6, 0    ; 
    db 8, 18, 32, (3 % (be32 - bs32)), 7, 15, 7, 0    ; 
    db 4, 17, 15, (3 % (be15 - bs15)), 5, 6, 7, 0    ; 
    db 1, 24, 51, (1 % (be51 - bs51)), 3, 15, 6, 0    ; 
    db 1, 23, 35, (0 % (be35 - bs35)), 1, 15, 6, 0    ; 
    db 1, 15, 37, (2 % (be37 - bs37)), 10, 15, 6, 0    ; 
    db 8, 27, 11, (0 % (be11 - bs11)), 4, 15, 7, 0    ; 
    db 1, 25, 43, (3 % (be43 - bs43)), 5, 6, 7, 0    ; 
    db 4, 13, 29, (4 % (be29 - bs29)), 5, 15, 7, 0    ; 
    db 1, 23, 45, (1 % (be45 - bs45)), 11, 15, 7, 0    ; 
    db 0, 3, 31, (4 % (be31 - bs31)), 0, 7, 7, 0    ; 
    db 0, 2, 59, 0x80, 1, 15, 5, 0    ; 
    db 1, 22, 48, (2 % (be48 - bs48)), 6, 15, 7, 0    ; 
    db 1, 6, 18, (5 % (be18 - bs18)), 9, 6, 7, 0    ; 
    db 3, 21, 30, (3 % (be30 - bs30)), 4, 15, 5, 0    ; 
    db 8, 9, 48, (0 % (be48 - bs48)), 0, 6, 5, 0    ; 
    db 4, 6, 11, (3 % (be11 - bs11)), 2, 15, 7, 0    ; 
    db 3, 12, 28, (1 % (be28 - bs28)), 3, 15, 6, 0    ; 
    db 0, 25, 36, (6 % (be36 - bs36)), 5, 15, 7, 0    ; 
    db 1, 30, 19, (0 % (be19 - bs19)), 4, 6, 7, 0    ; 
    db 3, 12, 29, (6 % (be29 - bs29)), 5, 7, 7, 0    ; 
    db 1, 2, 33, (4 % (be33 - bs33)), 8, 7, 7, 0    ; 
    db 1, 31, 5, (2 % (be5 - bs5)), 11, 7, 5, 0    ; 
    db 9, 4, 16, (2 % (be16 - bs16)), 8, 7, 5, 0    ; 
    db 5, 15, 43, (3 % (be43 - bs43)), 0, 7, 7, 0    ; 
    db 4, 18, 56, (4 % (be56 - bs56)), 9, 15, 7, 0    ; 
    db 7, 28, 10, (0 % (be10 - bs10)), 5, 15, 5, 0    ; 
    db 1, 26, 14, (5 % (be14 - bs14)), 8, 7, 7, 0    ; 
    db 1, 6, 3, (2 % (be3 - bs3)), 2, 6, 6, 0    ; 
    db 8, 0, 17, (0 % (be17 - bs17)), 2, 15, 5, 0    ; 
    db 6, 12, 45, (1 % (be45 - bs45)), 4, 15, 7, 0    ; 
    db 4, 0, 48, (5 % (be48 - bs48)), 10, 15, 6, 0    ; 
    db 7, 2, 22, (1 % (be22 - bs22)), 6, 7, 7, 0    ; 
    db 1, 15, 25, (2 % (be25 - bs25)), 3, 7, 6, 0    ; 
    db 6, 6, 41, (3 % (be41 - bs41)), 10, 15, 5, 0    ; 
    db 1, 13, 31, (2 % (be31 - bs31)), 2, 7, 6, 0    ; 
    db 9, 14, 39, (5 % (be39 - bs39)), 3, 15, 7, 0    ; 
    db 7, 26, 14, (6 % (be14 - bs14)), 5, 7, 7, 0    ; 
    db 5, 7, 35, (0 % (be35 - bs35)), 9, 7, 7, 0    ; 
    db 1, 14, 7, (0 % (be7 - bs7)), 9, 15, 6, 0    ; 
    db 1, 11, 14, (1 % (be14 - bs14)), 11, 15, 6, 0    ; 
    db 2, 16, 35, (0 % (be35 - bs35)), 1, 7, 7, 0    ; 
    db 1, 22, 25, (4 % (be25 - bs25)), 2, 6, 5, 0    ; 
    db 5, 3, 37, (0 % (be37 - bs37)), 8, 15, 7, 0    ; 
    db 2, 12, 23, (2 % (be23 - bs23)), 3, 15, 7, 0    ; 
    db 0, 26, 3, (1 % (be3 - bs3)), 8, 7, 6, 0    ; 
    db 1, 11, 23, (5 % (be23 - bs23)), 8, 7, 7, 0    ; 
    db 4, 7, 2, (0 % (be2 - bs2)), 9, 15, 7, 0    ; 
    db 1, 25, 1, (0 % (be1 - bs1)), 6, 6, 6, 0    ; 
    db 4, 14, 51, (2 % (be51 - bs51)), 9, 15, 5, 0    ; 
    db 7, 20, 38, (0 % (be38 - bs38)), 1, 6, 5, 0    ; 
    db 6, 10, 50, (0 % (be50 - bs50)), 5, 15, 7, 0    ; 
    db 4, 30, 36, (0 % (be36 - bs36)), 11, 15, 6, 0    ; 
    db 1, 2, 36, (0 % (be36 - bs36)), 8, 15, 6, 0    ; 
    db 1, 24, 51, (0 % (be51 - bs51)), 4, 15, 7, 0    ; 
    db 4, 13, 23, (1 % (be23 - bs23)), 2, 7, 6, 0    ; 
    db 1, 4, 29, (5 % (be29 - bs29)), 5, 15, 7, 0    ; 
    db 0, 21, 13, (1 % (be13 - bs13)), 7, 15, 5, 0    ; 
    db 9, 19, 20, (1 % (be20 - bs20)), 2, 7, 7, 0    ; 
    db 3, 18, 47, (0 % (be47 - bs47)), 3, 15, 5, 0    ; 
    db 1, 23, 37, (4 % (be37 - bs37)), 1, 15, 6, 0    ; 
    db 1, 30, 32, (6 % (be32 - bs32)), 0, 15, 7, 0    ; 
    db 4, 4, 24, (6 % (be24 - bs24)), 7, 7, 7, 0    ; 
    db 5, 2, 25, (5 % (be25 - bs25)), 8, 15, 5, 0    ; 
    db 2, 13, 24, (6 % (be24 - bs24)), 11, 6, 7, 0    ; 
    db 2, 27, 23, (0 % (be23 - bs23)), 11, 6, 6, 0    ; 
    db 2, 13, 0, (2 % (be0 - bs0)), 5, 15, 7, 0    ; 
    db 7, 18, 60, 0x80, 11, 15, 7, 0    ; 
    db 1, 15, 15, (4 % (be15 - bs15)), 6, 6, 6, 0    ; 
    db 9, 5, 50, (0 % (be50 - bs50)), 8, 7, 7, 0    ; 
    db 3, 13, 25, (6 % (be25 - bs25)), 8, 6, 7, 0    ; 
    db 2, 9, 7, (1 % (be7 - bs7)), 6, 7, 6, 0    ; 
    db 3, 1, 43, (4 % (be43 - bs43)), 11, 6, 7, 0    ; 
    db 9, 22, 60, (6 % (be60 - bs60)), 2, 7, 7, 0    ; 
    db 5, 20, 21, (3 % (be21 - bs21)), 2, 15, 7, 0    ; 
    db 4, 6, 4, (1 % (be4 - bs4)), 5, 15, 6, 0    ; 
    db 5, 29, 17, (0 % (be17 - bs17)), 11, 6, 7, 0    ; 
    db 8, 1, 46, (5 % (be46 - bs46)), 11, 7, 5, 0    ; 
    db 8, 2, 26, (1 % (be26 - bs26)), 0, 7, 7, 0    ; 
    db 1, 20, 12, (4 % (be12 - bs12)), 9, 15, 6, 0    ; 
    db 2, 3, 51, (1 % (be51 - bs51)), 6, 7, 7, 0    ; 
    db 8, 19, 9, (6 % (be9 - bs9)), 2, 15, 7, 0    ; 
    db 2, 1, 6, (3 % (be6 - bs6)), 11, 15, 6, 0    ; 
    db 1, 20, 5, (3 % (be5 - bs5)), 1, 15, 7, 0    ; 
    db 2, 21, 32, (6 % (be32 - bs32)), 9, 6, 7, 0    ; 
    db 1, 12, 21, (0 % (be21 - bs21)), 2, 15, 6, 0    ; 
    db 4, 25, 44, (0 % (be44 - bs44)), 8, 15, 7, 0    ; 
    db 6, 17, 24, (0 % (be24 - bs24)), 5, 15, 7, 0    ; 
    db 5, 1, 18, (1 % (be18 - bs18)), 8, 15, 7, 0    ; 
    db 0, 19, 5, (6 % (be5 - bs5)), 10, 15, 6, 0    ; 
    db 10, 25, 27, (0 % (be27 - bs27)), 1, 7, 5, 0    ; 
    db 2, 25, 52, (2 % (be52 - bs52)), 4, 6, 7, 0    ; 
    db 2, 22, 44, (4 % (be44 - bs44)), 7, 15, 5, 0    ; 
    db 8, 24, 4, (1 % (be4 - bs4)), 9, 15, 5, 0    ; 
    db 1, 2, 47, (4 % (be47 - bs47)), 2, 6, 5, 0    ; 
    db 0, 24, 58, (6 % (be58 - bs58)), 11, 15, 7, 0    ; 
    db 7, 12, 4, (1 % (be4 - bs4)), 1, 15, 7, 0    ; 
    db 7, 4, 20, (0 % (be20 - bs20)), 10, 15, 7, 0    ; 
    db 6, 9, 43, (5 % (be43 - bs43)), 4, 15, 6, 0    ; 
    db 3, 31, 57, (1 % (be57 - bs57)), 1, 7, 7, 0    ; 
    db 1, 1, 2, (0 % (be2 - bs2)), 1, 7, 7, 0    ; 
    db 6, 16, 37, (2 % (be37 - bs37)), 0, 15, 5, 0    ; 
    db 10, 17, 8, (5 % (be8 - bs8)), 2, 7, 7, 0    ; 
    db 3, 18, 3, (5 % (be3 - bs3)), 1, 15, 7, 0    ; 
    db 7, 30, 35, (4 % (be35 - bs35)), 11, 7, 7, 0    ; 
    db 0, 6, 53, (3 % (be53 - bs53)), 5, 15, 7, 0    ; 
    db 1, 18, 52, (6 % (be52 - bs52)), 0, 6, 6, 0    ; 
    db 5, 16, 12, (4 % (be12 - bs12)), 8, 7, 6, 0    ; 
    db 10, 24, 22, (3 % (be22 - bs22)), 3, 15, 6, 0    ; 
    db 1, 18, 10, (0 % (be10 - bs10)), 9, 7, 7, 0    ; 
    db 5, 28, 42, (0 % (be42 - bs42)), 0, 6, 7, 0    ; 
    db 1, 31, 58, (5 % (be58 - bs58)), 2, 7, 7, 0    ; 
    db 1, 22, 21, (3 % (be21 - bs21)), 3, 7, 7, 0    ; 
    db 11, 6, 40, (1 % (be40 - bs40)), 1, 15, 6, 0    ; 
    db 1, 20, 6, (0 % (be6 - bs6)), 4, 15, 7, 0    ; 
    db 10, 13, 26, (0 % (be26 - bs26)), 0, 15, 5, 0    ; 
    db 4, 15, 11, (1 % (be11 - bs11)), 9, 7, 7, 0    ; 
    db 10, 0, 29, (6 % (be29 - bs29)), 1, 7, 7, 0    ; 
    db 5, 30, 4, (4 % (be4 - bs4)), 10, 7, 5, 0    ; 
    db 7, 14, 44, (2 % (be44 - bs44)), 4, 7, 7, 0    ; 
    db 8, 14, 31, (6 % (be31 - bs31)), 4, 7, 6, 0    ; 
    db 1, 9, 58, (0 % (be58 - bs58)), 11, 15, 7, 0    ; 
    db 2, 27, 42, (0 % (be42 - bs42)), 2, 6, 5, 0    ; 
    db 6, 1, 42, (3 % (be42 - bs42)), 1, 15, 7, 0    ; 
    db 10, 7, 4, (3 % (be4 - bs4)), 1, 7, 7, 0    ; 
    db 10, 15, 5, (0 % (be5 - bs5)), 1, 7, 7, 0    ; 
    db 1, 31, 33, (2 % (be33 - bs33)), 3, 7, 6, 0    ; 
    db 11, 0, 10, (3 % (be10 - bs10)), 1, 7, 6, 0    ; 
    db 7, 15, 3, (6 % (be3 - bs3)), 1, 7, 5, 0    ; 
    db 1, 9, 2, (2 % (be2 - bs2)), 10, 15, 7, 0    ; 
    db 11, 31, 27, (3 % (be27 - bs27)), 10, 15, 7, 0    ; 
    db 7, 23, 57, (1 % (be57 - bs57)), 2, 15, 7, 0    ; 
    db 5, 24, 57, (0 % (be57 - bs57)), 2, 15, 7, 0    ; 
    db 11, 5, 51, (1 % (be51 - bs51)), 9, 15, 7, 0    ; 
    db 1, 22, 8, (4 % (be8 - bs8)), 8, 15, 5, 0    ; 
    db 10, 2, 37, (0 % (be37 - bs37)), 7, 7, 7, 0    ; 
    db 2, 0, 2, (6 % (be2 - bs2)), 0, 15, 7, 0    ; 
    db 1, 18, 44, (0 % (be44 - bs44)), 7, 6, 7, 0    ; 
    db 1, 15, 18, (1 % (be18 - bs18)), 0, 15, 7, 0    ; 
    db 10, 12, 0, (5 % (be0 - bs0)), 10, 6, 6, 0    ; 
    db 7, 0, 28, (6 % (be28 - bs28)), 3, 6, 7, 0    ; 
    db 3, 0, 57, (4 % (be57 - bs57)), 2, 7, 7, 0    ; 
    db 10, 11, 38, (1 % (be38 - bs38)), 8, 15, 7, 0    ; 
    db 11, 29, 1, (6 % (be1 - bs1)), 11, 15, 7, 0    ; 
    db 3, 3, 12, (1 % (be12 - bs12)), 1, 15, 7, 0    ; 
    db 9, 20, 28, (0 % (be28 - bs28)), 9, 6, 7, 0    ; 
    db 0, 31, 37, (4 % (be37 - bs37)), 1, 7, 7, 0    ; 
    db 11, 7, 8, (3 % (be8 - bs8)), 2, 15, 5, 0    ; 
    db 4, 10, 59, 0x80, 0, 6, 5, 0    ; 
    db 9, 26, 55, (4 % (be55 - bs55)), 7, 6, 7, 0    ; 
    db 11, 13, 16, (5 % (be16 - bs16)), 8, 15, 7, 0    ; 
    db 10, 18, 54, (0 % (be54 - bs54)), 2, 7, 7, 0    ; 
    db 1, 18, 52, (6 % (be52 - bs52)), 4, 15, 7, 0    ; 
    db 4, 8, 46, (4 % (be46 - bs46)), 11, 15, 7, 0    ; 
    db 1, 5, 18, (0 % (be18 - bs18)), 1, 7, 7, 0    ; 
    db 2, 17, 44, (0 % (be44 - bs44)), 3, 15, 7, 0    ; 
    db 0, 12, 13, (2 % (be13 - bs13)), 10, 15, 5, 0    ; 
    db 2, 30, 23, (1 % (be23 - bs23)), 7, 15, 7, 0    ; 
    db 1, 0, 20, (2 % (be20 - bs20)), 8, 6, 7, 0    ; 
    db 3, 12, 50, (6 % (be50 - bs50)), 7, 7, 7, 0    ; 
    db 2, 17, 20, (1 % (be20 - bs20)), 2, 15, 7, 0    ; 
    db 6, 31, 60, 0x80, 8, 6, 5, 0    ; 
    db 10, 18, 2, (5 % (be2 - bs2)), 0, 15, 7, 0    ; 
    db 5, 11, 16, (1 % (be16 - bs16)), 10, 7, 7, 0    ; 
    db 10, 18, 54, (0 % (be54 - bs54)), 11, 7, 6, 0    ; 
    db 7, 30, 44, (0 % (be44 - bs44)), 5, 7, 7, 0    ; 
    db 1, 20, 18, (6 % (be18 - bs18)), 1, 15, 6, 0    ; 
    db 4, 28, 59, 0x80, 1, 15, 6, 0    ; 
    db 1, 30, 55, (0 % (be55 - bs55)), 8, 7, 7, 0    ; 
    db 0, 9, 20, (6 % (be20 - bs20)), 5, 15, 7, 0    ; 
    db 7, 2, 35, (1 % (be35 - bs35)), 11, 6, 7, 0    ; 
    db 1, 26, 4, (5 % (be4 - bs4)), 0, 15, 7, 0    ; 
    db 9, 31, 48, (6 % (be48 - bs48)), 0, 6, 7, 0    ; 
    db 10, 22, 48, (1 % (be48 - bs48)), 6, 15, 7, 0    ; 
    db 2, 25, 27, (4 % (be27 - bs27)), 0, 15, 7, 0    ; 
    db 0, 20, 4, (5 % (be4 - bs4)), 5, 15, 7, 0    ; 
    db 10, 6, 56, (0 % (be56 - bs56)), 8, 6, 7, 0    ; 
    db 1, 11, 52, (6 % (be52 - bs52)), 1, 6, 7, 0    ; 
    db 4, 30, 30, (0 % (be30 - bs30)), 1, 7, 6, 0    ; 
    db 7, 14, 29, (6 % (be29 - bs29)), 8, 6, 5, 0    ; 
    db 6, 17, 59, 0x80, 11, 7, 7, 0    ; 
    db 9, 3, 0, (2 % (be0 - bs0)), 10, 7, 6, 0    ; 
    db 4, 20, 8, (1 % (be8 - bs8)), 1, 15, 5, 0    ; 
    db 4, 8, 33, (3 % (be33 - bs33)), 3, 15, 7, 0    ; 
    db 8, 25, 8, (2 % (be8 - bs8)), 1, 6, 7, 0    ; 
    db 4, 12, 52, (0 % (be52 - bs52)), 5, 15, 6, 0    ; 
    db 1, 26, 53, (3 % (be53 - bs53)), 2, 6, 7, 0    ; 
    db 8, 22, 55, (1 % (be55 - bs55)), 4, 7, 5, 0    ; 
    db 4, 18, 18, (2 % (be18 - bs18)), 1, 7, 6, 0    ; 
    db 0, 13, 52, (5 % (be52 - bs52)), 1, 7, 5, 0    ; 
    db 1, 27, 49, (2 % (be49 - bs49)), 0, 7, 7, 0    ; 
    db 6, 2, 32, (5 % (be32 - bs32)), 10, 15, 7, 0    ; 
    db 1, 4, 6, (0 % (be6 - bs6)), 9, 15, 7, 0    ; 
    db 11, 0, 26, (2 % (be26 - bs26)), 2, 6, 7, 0    ; 
    db 11, 8, 27, (1 % (be27 - bs27)), 0, 15, 7, 0    ; 
    db 9, 9, 42, (2 % (be42 - bs42)), 3, 15, 5, 0    ; 
    db 1, 5, 33, (1 % (be33 - bs33)), 5, 7, 6, 0    ; 
    db 8, 21, 17, (0 % (be17 - bs17)), 11, 6, 7, 0    ; 
    db 3, 4, 30, (1 % (be30 - bs30)), 5, 7, 7, 0    ; 
    db 9, 24, 55, (2 % (be55 - bs55)), 3, 7, 5, 0    ; 
    db 1, 11, 28, (0 % (be28 - bs28)), 2, 15, 7, 0    ; 
    db 8, 0, 43, (6 % (be43 - bs43)), 1, 7, 7, 0    ; 
    db 7, 15, 13, (6 % (be13 - bs13)), 0, 15, 7, 0    ; 
    db 1, 8, 13, (5 % (be13 - bs13)), 1, 7, 5, 0    ; 
    db 1, 28, 14, (4 % (be14 - bs14)), 7, 6, 7, 0    ; 
    db 7, 26, 49, (2 % (be49 - bs49)), 1, 7, 7, 0    ; 
    db 4, 7, 53, (6 % (be53 - bs53)), 0, 7, 7, 0    ; 
    db 8, 30, 2, (1 % (be2 - bs2)), 7, 6, 7, 0    ; 
    db 9, 30, 18, (2 % (be18 - bs18)), 8, 6, 7, 0    ; 
    db 6, 1, 45, (5 % (be45 - bs45)), 1, 6, 7, 0    ; 
    db 3, 10, 6, (2 % (be6 - bs6)), 6, 7, 7, 0    ; 
    db 6, 17, 42, (2 % (be42 - bs42)), 2, 7, 6, 0    ; 
    db 1, 28, 59, 0x80, 1, 7, 7, 0    ; 
    db 10, 6, 44, (0 % (be44 - bs44)), 5, 15, 7, 0    ; 
    db 10, 18, 56, (0 % (be56 - bs56)), 8, 6, 5, 0    ; 
    db 6, 17, 52, (4 % (be52 - bs52)), 5, 15, 7, 0    ; 
    db 10, 23, 11, (1 % (be11 - bs11)), 0, 15, 7, 0    ; 
    db 8, 2, 60, 0x80, 1, 15, 7, 0    ; 
    db 11, 22, 21, (1 % (be21 - bs21)), 6, 7, 7, 0    ; 
    db 1, 30, 54, (0 % (be54 - bs54)), 5, 7, 7, 0    ; 
    db 1, 18, 56, (0 % (be56 - bs56)), 2, 15, 6, 0    ; 
    db 9, 26, 42, (0 % (be42 - bs42)), 5, 6, 6, 0    ; 
    db 7, 22, 28, (0 % (be28 - bs28)), 1, 15, 7, 0    ; 
    db 1, 29, 6, (2 % (be6 - bs6)), 7, 15, 6, 0    ; 
    db 1, 28, 39, (6 % (be39 - bs39)), 5, 7, 5, 0    ; 
    db 3, 29, 47, (5 % (be47 - bs47)), 6, 7, 7, 0    ; 
    db 1, 9, 53, (2 % (be53 - bs53)), 5, 15, 6, 0    ; 
    db 8, 13, 53, (5 % (be53 - bs53)), 3, 7, 6, 0    ; 
    db 9, 23, 60, (0 % (be60 - bs60)), 11, 15, 7, 0    ; 
    db 11, 18, 18, (2 % (be18 - bs18)), 1, 15, 6, 0    ; 
    db 9, 6, 2, (2 % (be2 - bs2)), 1, 15, 7, 0    ; 
    db 0, 1, 2, (0 % (be2 - bs2)), 6, 7, 5, 0    ; 
    db 11, 5, 32, (1 % (be32 - bs32)), 6, 7, 7, 0    ; 
    db 0, 13, 34, (6 % (be34 - bs34)), 2, 7, 7, 0    ; 
    db 7, 15, 11, (4 % (be11 - bs11)), 2, 15, 5, 0    ; 
    db 2, 11, 34, (3 % (be34 - bs34)), 6, 7, 7, 0    ; 
    db 8, 30, 13, (1 % (be13 - bs13)), 6, 15, 7, 0    ; 
    db 1, 9, 0, (1 % (be0 - bs0)), 6, 6, 7, 0    ; 
    db 8, 17, 4, (1 % (be4 - bs4)), 4, 6, 5, 0    ; 
    db 1, 2, 2, (4 % (be2 - bs2)), 0, 7, 7, 0    ; 
    db 6, 16, 15, (4 % (be15 - bs15)), 2, 15, 6, 0    ; 
    db 11, 9, 33, (1 % (be33 - bs33)), 3, 15, 7, 0    ; 
    db 11, 22, 56, (4 % (be56 - bs56)), 1, 15, 6, 0    ; 
    db 4, 25, 6, (1 % (be6 - bs6)), 4, 15, 7, 0    ; 
    db 8, 30, 6, (6 % (be6 - bs6)), 10, 15, 7, 0    ; 
    db 2, 27, 44, (4 % (be44 - bs44)), 8, 15, 6, 0    ; 
    db 8, 4, 46, (0 % (be46 - bs46)), 1, 15, 5, 0    ; 
    db 1, 15, 39, (1 % (be39 - bs39)), 7, 6, 7, 0    ; 
    db 1, 12, 34, (1 % (be34 - bs34)), 3, 15, 7, 0    ; 
    db 4, 18, 25, (1 % (be25 - bs25)), 5, 15, 7, 0    ; 
    db 2, 0, 4, (1 % (be4 - bs4)), 10, 15, 7, 0    ; 
    db 2, 19, 23, (4 % (be23 - bs23)), 11, 7, 5, 0    ; 
    db 4, 8, 43, (0 % (be43 - bs43)), 6, 6, 7, 0    ; 
    db 1, 18, 18, (0 % (be18 - bs18)), 9, 15, 7, 0    ; 
    db 11, 19, 52, (1 % (be52 - bs52)), 1, 15, 6, 0    ; 
    db 11, 9, 39, (2 % (be39 - bs39)), 0, 15, 5, 0    ; 
    db 8, 22, 31, (0 % (be31 - bs31)), 9, 15, 6, 0    ; 
    db 3, 15, 26, (4 % (be26 - bs26)), 4, 15, 7, 0    ; 
    db 1, 26, 22, (5 % (be22 - bs22)), 1, 15, 7, 0    ; 
    db 2, 22, 60, (2 % (be60 - bs60)), 8, 6, 7, 0    ; 
    db 3, 10, 12, (3 % (be12 - bs12)), 4, 15, 7, 0    ; 
    db 10, 19, 49, (5 % (be49 - bs49)), 2, 7, 7, 0    ; 
    db 1, 3, 7, (1 % (be7 - bs7)), 8, 6, 5, 0    ; 
    db 1, 2, 17, (5 % (be17 - bs17)), 11, 15, 7, 0    ; 
    db 1, 4, 42, (0 % (be42 - bs42)), 1, 7, 6, 0    ; 
    db 1, 26, 28, (2 % (be28 - bs28)), 5, 7, 7, 0    ; 
    db 1, 31, 17, (6 % (be17 - bs17)), 8, 15, 7, 0    ; 
    db 4, 7, 50, (0 % (be50 - bs50)), 1, 7, 6, 0    ; 
    db 1, 6, 38, (0 % (be38 - bs38)), 10, 15, 6, 0    ; 
    db 1, 30, 3, (3 % (be3 - bs3)), 7, 6, 7, 0    ; 
    db 2, 19, 3, (0 % (be3 - bs3)), 2, 15, 6, 0    ; 
    db 4, 11, 3, (5 % (be3 - bs3)), 8, 6, 6, 0    ; 
    db 1, 24, 20, (1 % (be20 - bs20)), 8, 15, 6, 0    ; 
    db 1, 26, 33, (0 % (be33 - bs33)), 4, 7, 7, 0    ; 
    db 4, 15, 59, 0x80, 11, 15, 7, 0    ; 
    db 0, 11, 30, (2 % (be30 - bs30)), 4, 7, 7, 0    ; 
    db 7, 22, 50, (3 % (be50 - bs50)), 0, 6, 5, 0    ; 
    db 1, 11, 30, (0 % (be30 - bs30)), 11, 15, 7, 0    ; 
    db 1, 19, 26, (1 % (be26 - bs26)), 1, 6, 7, 0    ; 
    db 8, 26, 1, (2 % (be1 - bs1)), 3, 7, 7, 0    ; 
    db 2, 10, 0, (0 % (be0 - bs0)), 1, 15, 5, 0    ; 
    db 1, 19, 40, (3 % (be40 - bs40)), 11, 15, 6, 0    ; 
    db 1, 19, 36, (3 % (be36 - bs36)), 5, 7, 7, 0    ; 
    db 9, 14, 2, (3 % (be2 - bs2)), 1, 7, 7, 0    ; 
    db 1, 26, 22, (1 % (be22 - bs22)), 1, 7, 7, 0    ; 
    db 8, 30, 53, (0 % (be53 - bs53)), 3, 15, 7, 0    ; 
    db 4, 15, 26, (5 % (be26 - bs26)), 2, 15, 5, 0    ; 
    db 2, 10, 7, (0 % (be7 - bs7)), 1, 15, 7, 0    ; 
    db 6, 9, 17, (1 % (be17 - bs17)), 2, 15, 7, 0    ; 
    db 1, 18, 44, (0 % (be44 - bs44)), 8, 6, 7, 0    ; 
    db 1, 30, 0, (0 % (be0 - bs0)), 9, 15, 7, 0    ; 
    db 6, 25, 37, (1 % (be37 - bs37)), 11, 6, 7, 0    ; 
    db 4, 29, 24, (3 % (be24 - bs24)), 1, 15, 7, 0    ; 
    db 9, 27, 29, (4 % (be29 - bs29)), 1, 15, 7, 0    ; 
    db 9, 10, 35, (6 % (be35 - bs35)), 1, 15, 6, 0    ; 
    db 1, 24, 38, (2 % (be38 - bs38)), 3, 7, 6, 0    ; 
    db 8, 20, 37, (3 % (be37 - bs37)), 7, 15, 7, 0    ; 
    db 0, 31, 11, (5 % (be11 - bs11)), 1, 7, 7, 0    ; 
    db 3, 16, 25, (0 % (be25 - bs25)), 1, 15, 7, 0    ; 
    db 6, 0, 31, (6 % (be31 - bs31)), 8, 7, 7, 0    ; 
    db 9, 3, 32, (0 % (be32 - bs32)), 3, 15, 5, 0    ; 
    db 7, 18, 40, (0 % (be40 - bs40)), 0, 15, 7, 0    ; 
    db 3, 19, 6, (1 % (be6 - bs6)), 0, 15, 5, 0    ; 
    db 1, 8, 11, (0 % (be11 - bs11)), 1, 6, 5, 0    ; 
    db 1, 2, 20, (3 % (be20 - bs20)), 5, 6, 7, 0    ; 
    db 3, 31, 42, (1 % (be42 - bs42)), 3, 7, 7, 0    ; 
    db 0, 26, 3, (5 % (be3 - bs3)), 10, 6, 7, 0    ; 
    db 9, 11, 26, (0 % (be26 - bs26)), 1, 7, 7, 0    ; 
    db 11, 12, 28, (6 % (be28 - bs28)), 1, 6, 7, 0    ; 
    db 2, 16, 24, (5 % (be24 - bs24)), 11, 15, 7, 0    ; 
    db 3, 9, 13, (2 % (be13 - bs13)), 9, 7, 7, 0    ; 
    db 11, 14, 47, (0 % (be47 - bs47)), 8, 6, 6, 0    ; 
    db 3, 7, 0, (4 % (be0 - bs0)), 5, 7, 5, 0    ; 
    db 9, 30, 49, (0 % (be49 - bs49)), 1, 6, 6, 0    ; 
    db 6, 18, 15, (3 % (be15 - bs15)), 10, 15, 7, 0    ; 
    db 1, 31, 46, (4 % (be46 - bs46)), 6, 7, 5, 0    ; 
    db 0, 3, 57, (0 % (be57 - bs57)), 7, 15, 6, 0    ; 
    db 1, 4, 42, (5 % (be42 - bs42)), 9, 7, 7, 0    ; 
    db 6, 6, 22, (1 % (be22 - bs22)), 1, 6, 6, 0    ; 
    db 1, 11, 26, (4 % (be26 - bs26)), 6, 7, 7, 0    ; 
    db 7, 23, 25, (0 % (be25 - bs25)), 3, 15, 7, 0    ; 
    db 5, 14, 43, (1 % (be43 - bs43)), 7, 15, 7, 0    ; 
    db 1, 28, 58, (6 % (be58 - bs58)), 7, 7, 7, 0    ; 
    db 11, 16, 51, (0 % (be51 - bs51)), 1, 7, 7, 0    ; 
    db 3, 31, 26, (1 % (be26 - bs26)), 10, 15, 7, 0    ; 
    db 0, 20, 41, (1 % (be41 - bs41)), 7, 6, 7, 0    ; 
    db 5, 11, 37, (3 % (be37 - bs37)), 0, 7, 5, 0    ; 
    db 1, 1, 15, (6 % (be15 - bs15)), 11, 6, 5, 0    ; 
    db 4, 2, 17, (0 % (be17 - bs17)), 4, 15, 7, 0    ; 
    db 1, 13, 6, (3 % (be6 - bs6)), 0, 6, 5, 0    ; 
    db 5, 0, 24, (4 % (be24 - bs24)), 11, 15, 5, 0    ; 
    db 6, 14, 57, (0 % (be57 - bs57)), 2, 15, 5, 0    ; 
    db 1, 17, 46, (0 % (be46 - bs46)), 2, 15, 6, 0    ; 
    db 0, 5, 37, (0 % (be37 - bs37)), 6, 7, 7, 0    ; 
    db 11, 29, 23, (0 % (be23 - bs23)), 11, 6, 5, 0    ; 
    db 4, 9, 12, (0 % (be12 - bs12)), 10, 7, 7, 0    ; 
    db 4, 24, 28, (1 % (be28 - bs28)), 8, 15, 7, 0    ; 
    db 1, 10, 7, (3 % (be7 - bs7)), 1, 15, 6, 0    ; 
    db 1, 21, 5, (2 % (be5 - bs5)), 1, 15, 7, 0    ; 
    db 2, 15, 15, (5 % (be15 - bs15)), 1, 6, 7, 0    ; 
    db 1, 13, 30, (5 % (be30 - bs30)), 10, 15, 7, 0    ; 
    db 3, 21, 57, (3 % (be57 - bs57)), 9, 7, 7, 0    ; 
    db 0, 20, 16, (3 % (be16 - bs16)), 5, 15, 7, 0    ; 
    db 7, 0, 23, (1 % (be23 - bs23)), 5, 7, 7, 0    ; 
    db 0, 31, 2, (6 % (be2 - bs2)), 6, 6, 7, 0    ; 
    db 1, 10, 60, 0x80, 6, 7, 5, 0    ; 
    db 8, 31, 26, (0 % (be26 - bs26)), 8, 7, 7, 0    ; 
    db 11, 24, 38, (6 % (be38 - bs38)), 2, 6, 5, 0    ; 
    db 5, 27, 1, (2 % (be1 - bs1)), 1, 15, 6, 0    ; 
    db 9, 10, 56, (5 % (be56 - bs56)), 11, 7, 7, 0    ; 
    db 10, 4, 12, (4 % (be12 - bs12)), 10, 6, 5, 0    ; 
    db 0, 13, 21, (2 % (be21 - bs21)), 1, 7, 5, 0    ; 
    db 7, 29, 38, (0 % (be38 - bs38)), 1, 15, 7, 0    ; 
    db 7, 12, 42, (3 % (be42 - bs42)), 2, 15, 5, 0    ; 
    db 3, 21, 1, (1 % (be1 - bs1)), 9, 7, 7, 0    ; 
    db 4, 18, 38, (0 % (be38 - bs38)), 9, 15, 7, 0    ; 
    db 4, 21, 27, (3 % (be27 - bs27)), 0, 6, 7, 0    ; 
    db 3, 14, 52, (0 % (be52 - bs52)), 1, 6, 7, 0    ; 
    db 1, 18, 14, (5 % (be14 - bs14)), 1, 7, 7, 0    ; 
    db 0, 30, 50, (0 % (be50 - bs50)), 6, 15, 7, 0    ; 
    db 8, 19, 44, (1 % (be44 - bs44)), 7, 15, 7, 0    ; 
    db 3, 2, 17, (1 % (be17 - bs17)), 2, 7, 7, 0    ; 
    db 3, 1, 1, (5 % (be1 - bs1)), 4, 15, 7, 0    ; 
    db 2, 23, 49, (0 % (be49 - bs49)), 5, 15, 7, 0    ; 
    db 4, 8, 55, (2 % (be55 - bs55)), 3, 15, 6, 0    ; 
    db 9, 0, 22, (0 % (be22 - bs22)), 1, 7, 6, 0    ; 
    db 7, 6, 39, (6 % (be39 - bs39)), 1, 15, 7, 0    ; 
    db 1, 10, 4, (6 % (be4 - bs4)), 6, 15, 7, 0    ; 
    db 4, 29, 2, (0 % (be2 - bs2)), 3, 7, 6, 0    ; 
    db 10, 28, 42, (6 % (be42 - bs42)), 7, 15, 7, 0    ; 
    db 4, 14, 52, (4 % (be52 - bs52)), 3, 15, 6, 0    ; 
    db 10, 5, 42, (1 % (be42 - bs42)), 9, 6, 5, 0    ; 
    db 9, 9, 60, (1 % (be60 - bs60)), 7, 15, 7, 0    ; 
    db 2, 22, 47, (5 % (be47 - bs47)), 10, 15, 7, 0    ; 
    db 5, 16, 10, (2 % (be10 - bs10)), 2, 15, 6, 0    ; 
    db 10, 18, 10, (5 % (be10 - bs10)), 10, 15, 7, 0    ; 
    db 10, 2, 25, (1 % (be25 - bs25)), 8, 7, 7, 0    ; 
    db 4, 24, 12, (5 % (be12 - bs12)), 4, 15, 7, 0    ; 
    db 1, 7, 42, (4 % (be42 - bs42)), 1, 7, 6, 0    ; 
    db 1, 7, 58, (1 % (be58 - bs58)), 1, 7, 7, 0    ; 
    db 2, 14, 26, (3 % (be26 - bs26)), 8, 7, 7, 0    ; 
    db 7, 15, 16, (0 % (be16 - bs16)), 1, 7, 6, 0    ; 
    db 1, 27, 16, (3 % (be16 - bs16)), 2, 15, 7, 0    ; 
    db 6, 0, 60, 0x80, 2, 6, 7, 0    ; 
    db 10, 11, 56, (4 % (be56 - bs56)), 3, 15, 7, 0    ; 
    db 11, 11, 58, (1 % (be58 - bs58)), 5, 7, 7, 0    ; 
    db 5, 1, 59, 0x80, 3, 7, 5, 0    ; 
    db 3, 11, 46, (0 % (be46 - bs46)), 2, 7, 5, 0    ; 
    db 1, 25, 30, (3 % (be30 - bs30)), 1, 15, 6, 0    ; 
    db 1, 21, 2, (0 % (be2 - bs2)), 6, 6, 6, 0    ; 
    db 0, 29, 16, (1 % (be16 - bs16)), 11, 15, 7, 0    ; 
    db 1, 6, 53, (4 % (be53 - bs53)), 1, 15, 6, 0    ; 
    db 1, 8, 12, (1 % (be12 - bs12)), 1, 7, 7, 0    ; 
    db 7, 13, 11, (6 % (be11 - bs11)), 2, 6, 5, 0    ; 
    db 11, 1, 44, (5 % (be44 - bs44)), 2, 7, 7, 0    ; 
    db 6, 12, 52, (5 % (be52 - bs52)), 2, 7, 5, 0    ; 
    db 3, 19, 18, (4 % (be18 - bs18)), 5, 7, 7, 0    ; 
    db 3, 29, 26, (0 % (be26 - bs26)), 6, 7, 7, 0    ; 
    db 11, 13, 18, (0 % (be18 - bs18)), 11, 15, 5, 0    ; 
    db 4, 14, 22, (1 % (be22 - bs22)), 5, 7, 5, 0    ; 
    db 0, 11, 16, (0 % (be16 - bs16)), 8, 7, 6, 0    ; 
    db 11, 27, 58, (1 % (be58 - bs58)), 11, 15, 7, 0    ; 
    db 7, 22, 40, (1 % (be40 - bs40)), 1, 15, 6, 0    ; 
    db 4, 11, 46, (0 % (be46 - bs46)), 1, 15, 7, 0    ; 
    db 1, 25, 38, (6 % (be38 - bs38)), 9, 7, 7, 0    ; 
    db 9, 8, 10, (6 % (be10 - bs10)), 7, 15, 7, 0    ; 
    db 2, 27, 25, (1 % (be25 - bs25)), 7, 15, 7, 0    ; 
    db 4, 30, 38, (4 % (be38 - bs38)), 2, 15, 5, 0    ; 
    db 1, 2, 27, (4 % (be27 - bs27)), 8, 15, 7, 0    ; 
    db 1, 13, 55, (5 % (be55 - bs55)), 6, 15, 7, 0    ; 
    db 1, 22, 34, (3 % (be34 - bs34)), 3, 7, 5, 0    ; 
    db 0, 16, 49, (0 % (be49 - bs49)), 3, 7, 5, 0    ; 
    db 11, 8, 34, (4 % (be34 - bs34)), 6, 7, 6, 0    ; 
    db 3, 30, 54, (0 % (be54 - bs54)), 10, 15, 5, 0    ; 
    db 11, 10, 2, (2 % (be2 - bs2)), 6, 6, 5, 0    ; 
    db 1, 9, 44, (1 % (be44 - bs44)), 6, 7, 7, 0    ; 
    db 11, 16, 39, (0 % (be39 - bs39)), 1, 7, 6, 0    ; 
    db 5, 11, 27, (4 % (be27 - bs27)), 0, 7, 6, 0    ; 
    db 5, 29, 56, (0 % (be56 - bs56)), 10, 15, 7, 0    ; 
    db 3, 16, 26, (0 % (be26 - bs26)), 0, 7, 5, 0    ; 
    db 0, 16, 40, (6 % (be40 - bs40)), 1, 15, 7, 0    ; 
    db 0, 0, 17, (0 % (be17 - bs17)), 1, 15, 7, 0    ; 
    db 6, 9, 9, (5 % (be9 - bs9)), 4, 15, 7, 0    ; 
    db 1, 10, 8, (0 % (be8 - bs8)), 9, 6, 6, 0    ; 
    db 2, 7, 12, (1 % (be12 - bs12)), 6, 7, 7, 0    ; 
    db 6, 25, 30, (6 % (be30 - bs30)), 7, 15, 6, 0    ; 
    db 2, 27, 45, (0 % (be45 - bs45)), 2, 15, 7, 0    ; 
    db 10, 11, 31, (0 % (be31 - bs31)), 5, 7, 7, 0    ; 
    db 3, 14, 57, (4 % (be57 - bs57)), 3, 15, 6, 0    ; 
    db 5, 31, 48, (5 % (be48 - bs48)), 9, 15, 6, 0    ; 
    db 10, 27, 31, (5 % (be31 - bs31)), 7, 15, 7, 0    ; 
    db 5, 9, 50, (5 % (be50 - bs50)), 2, 7, 6, 0    ; 
    db 1, 28, 9, (6 % (be9 - bs9)), 3, 15, 7, 0    ; 
    db 11, 21, 39, (1 % (be39 - bs39)), 2, 7, 7, 0    ; 
    db 0, 17, 47, (1 % (be47 - bs47)), 11, 15, 7, 0    ; 
    db 4, 6, 14, (4 % (be14 - bs14)), 5, 15, 5, 0    ; 
    db 11, 23, 10, (1 % (be10 - bs10)), 11, 15, 7, 0    ; 
    db 7, 20, 39, (0 % (be39 - bs39)), 8, 7, 5, 0    ; 
    db 1, 2, 10, (3 % (be10 - bs10)), 2, 7, 7, 0    ; 
    db 0, 27, 32, (5 % (be32 - bs32)), 6, 15, 7, 0    ; 
    db 1, 2, 55, (3 % (be55 - bs55)), 3, 15, 5, 0    ; 
    db 9, 1, 58, (0 % (be58 - bs58)), 1, 15, 7, 0    ; 
    db 11, 0, 50, (6 % (be50 - bs50)), 4, 7, 5, 0    ; 
    db 3, 2, 30, (0 % (be30 - bs30)), 3, 7, 5, 0    ; 
    db 5, 27, 56, (0 % (be56 - bs56)), 0, 7, 7, 0    ; 
    db 2, 3, 14, (0 % (be14 - bs14)), 6, 7, 7, 0    ; 
    db 1, 14, 44, (1 % (be44 - bs44)), 1, 7, 7, 0    ; 
    db 2, 4, 16, (4 % (be16 - bs16)), 9, 15, 6, 0    ; 
    db 0, 23, 25, (4 % (be25 - bs25)), 0, 6, 6, 0    ; 
    db 4, 12, 26, (0 % (be26 - bs26)), 11, 6, 7, 0    ; 
    db 7, 8, 49, (0 % (be49 - bs49)), 1, 15, 7, 0    ; 
    db 1, 14, 60, 0x80, 6, 7, 7, 0    ; 
    db 5, 17, 27, (0 % (be27 - bs27)), 3, 7, 5, 0    ; 
    db 11, 0, 5, (4 % (be5 - bs5)), 7, 15, 7, 0    ; 
    db 6, 26, 21, (0 % (be21 - bs21)), 8, 7, 7, 0    ; 
    db 1, 12, 55, (0 % (be55 - bs55)), 6, 6, 7, 0    ; 
    db 1, 26, 57, (0 % (be57 - bs57)), 7, 7, 7, 0    ; 
    db 1, 12, 20, (6 % (be20 - bs20)), 8, 6, 7, 0    ; 
    db 7, 1, 47, (0 % (be47 - bs47)), 6, 15, 5, 0    ; 
    db 3, 22, 32, (5 % (be32 - bs32)), 7, 7, 7, 0    ; 
    db 3, 9, 9, (5 % (be9 - bs9)), 2, 7, 5, 0    ; 
    db 4, 29, 12, (1 % (be12 - bs12)), 1, 15, 7, 0    ; 
    db 6, 7, 36, (1 % (be36 - bs36)), 11, 15, 7, 0    ; 
    db 10, 16, 39, (6 % (be39 - bs39)), 4, 15, 5, 0    ; 
    db 0, 30, 32, (4 % (be32 - bs32)), 4, 7, 7, 0    ; 
    db 10, 5, 21, (2 % (be21 - bs21)), 10, 15, 6, 0    ; 
    db 1, 16, 10, (4 % (be10 - bs10)), 1, 15, 7, 0    ; 
    db 8, 29, 18, (5 % (be18 - bs18)), 2, 15, 6, 0    ; 
    db 3, 23, 53, (3 % (be53 - bs53)), 1, 15, 5, 0    ; 
    db 0, 25, 36, (2 % (be36 - bs36)), 0, 15, 7, 0    ; 
    db 4, 12, 12, (2 % (be12 - bs12)), 6, 7, 5, 0    ; 
    db 10, 28, 23, (0 % (be23 - bs23)), 2, 15, 7, 0    ; 
    db 1, 21, 31, (0 % (be31 - bs31)), 4, 7, 7, 0    ; 
    db 1, 27, 4, (1 % (be4 - bs4)), 10, 15, 7, 0    ; 
    db 7, 20, 45, (4 % (be45 - bs45)), 5, 15, 7, 0    ; 
    db 10, 2, 8, (6 % (be8 - bs8)), 4, 7, 7, 0    ; 
    db 6, 5, 9, (0 % (be9 - bs9)), 5, 7, 5, 0    ; 
    db 5, 9, 16, (4 % (be16 - bs16)), 6, 15, 7, 0    ; 
    db 1, 9, 42, (6 % (be42 - bs42)), 1, 15, 7, 0    ; 
    db 8, 2, 2, (0 % (be2 - bs2)), 1, 15, 6, 0    ; 
    db 1, 10, 28, (3 % (be28 - bs28)), 0, 7, 7, 0    ; 
    db 1, 1, 15, (0 % (be15 - bs15)), 9, 15, 6, 0    ; 
    db 8, 30, 36, (5 % (be36 - bs36)), 11, 15, 7, 0    ; 
    db 0, 19, 40, (5 % (be40 - bs40)), 0, 6, 7, 0    ; 
    db 5, 6, 17, (0 % (be17 - bs17)), 3, 7, 7, 0    ; 
    db 9, 19, 46, (4 % (be46 - bs46)), 1, 15, 5, 0    ; 
    db 10, 5, 8, (3 % (be8 - bs8)), 5, 15, 6, 0    ; 
    db 6, 12, 1, (6 % (be1 - bs1)), 10, 15, 5, 0    ; 
    db 1, 5, 47, (6 % (be47 - bs47)), 2, 15, 6, 0    ; 
    db 1, 26, 11, (0 % (be11 - bs11)), 11, 15, 7, 0    ; 
    db 1, 16, 37, (4 % (be37 - bs37)), 11, 7, 6, 0    ; 
    db 1, 26, 48, (2 % (be48 - bs48)), 1, 7, 7, 0    ; 
    db 1, 21, 24, (6 % (be24 - bs24)), 1, 15, 6, 0    ; 
    db 5, 15, 45, (3 % (be45 - bs45)), 1, 7, 7, 0    ; 
    db 9, 26, 55, (6 % (be55 - bs55)), 7, 15, 5, 0    ; 
    db 0, 27, 31, (1 % (be31 - bs31)), 6, 7, 5, 0    ; 
    db 10, 15, 18, (6 % (be18 - bs18)), 6, 15, 7, 0    ; 
    db 11, 2, 41, (6 % (be41 - bs41)), 0, 6, 5, 0    ; 
    db 1, 0, 34, (3 % (be34 - bs34)), 0, 6, 7, 0    ; 
    db 2, 14, 48, (0 % (be48 - bs48)), 9, 15, 7, 0    ; 
    db 1, 0, 14, (0 % (be14 - bs14)), 1, 7, 7, 0    ; 
    db 1, 29, 20, (0 % (be20 - bs20)), 4, 15, 7, 0    ; 
    db 10, 7, 60, 0x80, 4, 7, 7, 0    ; 
    db 1, 21, 19, (0 % (be19 - bs19)), 5, 15, 5, 0    ; 
    db 1, 15, 31, (1 % (be31 - bs31)), 8, 15, 5, 0    ; 
    db 3, 30, 0, (0 % (be0 - bs0)), 8, 6, 6, 0    ; 
    db 1, 2, 12, (0 % (be12 - bs12)), 1, 15, 7, 0    ; 
    db 2, 14, 48, (0 % (be48 - bs48)), 9, 6, 5, 0    ; 
    db 9, 18, 58, (1 % (be58 - bs58)), 8, 15, 6, 0    ; 
    db 1, 16, 15, (4 % (be15 - bs15)), 3, 6, 7, 0    ; 
    db 1, 6, 23, (2 % (be23 - bs23)), 9, 7, 6, 0    ; 
    db 1, 4, 46, (0 % (be46 - bs46)), 0, 15, 5, 0    ; 
    db 2, 27, 40, (6 % (be40 - bs40)), 5, 7, 5, 0    ; 
    db 11, 12, 50, (6 % (be50 - bs50)), 1, 15, 7, 0    ; 
    db 8, 4, 30, (0 % (be30 - bs30)), 2, 15, 5, 0    ; 
    db 1, 3, 3, (1 % (be3 - bs3)), 5, 15, 6, 0    ; 
    db 1, 7, 26, (0 % (be26 - bs26)), 6, 15, 7, 0    ; 
    db 3, 19, 34, (1 % (be34 - bs34)), 1, 7, 7, 0    ; 
    db 8, 20, 11, (5 % (be11 - bs11)), 6, 15, 7, 0    ; 
    db 7, 9, 36, (0 % (be36 - bs36)), 1, 15, 7, 0    ; 
    db 1, 5, 38, (1 % (be38 - bs38)), 2, 7, 7, 0    ; 
    db 10, 13, 22, (5 % (be22 - bs22)), 8, 15, 5, 0    ; 
    db 10, 17, 12, (4 % (be12 - bs12)), 10, 15, 7, 0    ; 
    db 11, 15, 54, (1 % (be54 - bs54)), 1, 15, 5, 0    ; 
    db 11, 11, 30, (4 % (be30 - bs30)), 7, 15, 7, 0    ; 
    db 1, 19, 15, (4 % (be15 - bs15)), 11, 6, 6, 0    ; 
    db 1, 9, 9, (1 % (be9 - bs9)), 4, 6, 7, 0    ; 
    db 5, 8, 54, (1 % (be54 - bs54)), 1, 7, 5, 0    ; 
    db 3, 16, 19, (6 % (be19 - bs19)), 3, 15, 7, 0    ; 
    db 1, 16, 17, (3 % (be17 - bs17)), 2, 15, 7, 0    ; 
NCASE equ 600
lv_end:

    mov al, 1
    out STATUS_PORT, al
    hlt
