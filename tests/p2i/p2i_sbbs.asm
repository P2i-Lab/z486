; p2i_sbbs.asm (P2i Lab, 2026-12-16): SBB r,r of one register behind an ALU instruction whose source lies in memory. The Fast
; core runs the pair without a dead clock (sbbs: hardwired_control.sv, z486.sv, data_unit.sv): the SBB executes in the cycle
; in which the memory operand's result and its carry are made, and takes that carry.
;   1 ADD, ADC, SUB, SBB, CMP, AND, OR, XOR r,[m], CMP [m],r, CMP [m],imm, TEST [m],r of 8, 16 and 32 bits, both carries in,
;     then SBB of a 32-, 16- and 8-bit register (low and high byte, both encodings): its register and its six flags against
;     what the same ALU instruction alone leaves in CF
;   2 sequences of such pairs and of what may follow them at once (the register stored, added, in an address; ADC, SBB, SETcc,
;     Jcc, INC, PUSHFD, RCL; the same register in both; the next such pair), on 24 places of the operand (across two double
;     words, two lines, two pages), in the L1 or not: every register, the flags and the memory against the same sequence
;     with three NOPs behind each instruction
;   3 the same with the operand's page absent (#PF once, then the instruction again)
;   4 the texture step of Quake's span loop, 400 times, against the same steps undone with CMP and SETB
;   5 the sequences of part 2 under the trap flag
; Port E4: each part's number as it begins; at the end the number of checks, 6, the number of #PF and of traps; after a failure:
; the part, the case, the place, the word found, the one expected. Status port E0: 01 pass, FF fail.
; +p2i_sbbs_off must give the same words; +p2i_sbbs_break=1 to 3 must fail.
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODEB   equ 0x00010000
PTAB    equ 0x00001000
VAR     equ 0x00030000
V_PART  equ VAR + 0x00
V_N     equ VAR + 0x04
V_RND   equ VAR + 0x08
V_PF    equ VAR + 0x0C
V_DB    equ VAR + 0x10
V_CASE  equ VAR + 0x14
V_FL    equ VAR + 0x18                  ; the flags before the sequence
V_EDI   equ VAR + 0x1C
V_MASK  equ VAR + 0x28
V_RET   equ VAR + 0x2C
REGS    equ VAR + 0x40                  ; what the sequence begins with: EAX ECX EDX EBP ESI
SAVA    equ VAR + 0x80                  ; the state behind the sequence with NOPs: PUSHAD, PUSHFD, then 80 bytes of memory
SAVB    equ VAR + 0x100                 ; and without
MEMI    equ VAR + 0x180                 ; the memory before: 80 bytes
PAGE1   equ 0x00060000                  ; two pages (frames 58h and 5Bh)
EVICT   equ 0x00068000
FMASK   equ 0x08D5

start:
    mov esp, 0x0002F000
    cld
    lgdt [CODEB + gdtr]
    lidt [CODEB + idtr]
    mov edi, VAR
    mov ecx, 0x100
    xor eax, eax
    rep stosd
    mov dword [V_RND], 0x2345671
    mov dword [PTAB + 0x60 * 4], 0x00058007
    mov dword [PTAB + 0x61 * 4], 0x0005B007
    mov eax, cr3
    mov cr3, eax

; ---- 1 ----
%macro ONE 3+                           ; the SBB's mask, the SBB (in braces), the ALU instruction (on DL / DX / EDX and [EDI])
    call set1
    popfd
    %3
    pushfd
    pop esi
    call set1
    popfd
    %3
    %2
    pushfd
    pop ebp
    mov dword [V_MASK], %1
    call chk1
%endmacro
%macro ALLS 1+                          ; one ALU instruction behind which every kind of SBB stands
    ONE 0xFFFFFFFF, {sbb ecx, ecx}, %1
    ONE 0xFFFFFFFF, {db 0x1B, 0xC9}, %1
    ONE 0x0000FFFF, {sbb cx, cx}, %1
    ONE 0x000000FF, {sbb cl, cl}, %1
    ONE 0x0000FF00, {sbb ch, ch}, %1
%endmacro
%macro ALLO 2                           ; every ALU instruction of one size
    ALLS add %1, [edi]
    ALLS adc %1, [edi]
    ALLS sub %1, [edi]
    ALLS sbb %1, [edi]
    ALLS cmp %1, [edi]
    ALLS and %1, [edi]
    ALLS or %1, [edi]
    ALLS xor %1, [edi]
    ALLS cmp [edi], %1
    ALLS cmp %2 [edi], 0x55
    ALLS test [edi], %1
%endmacro
    inc dword [V_PART]
    call part
    xor ebx, ebx
p1: mov edi, VAR + 0x200
    call rand
    mov [REGS + 8], eax
    call rand
    mov [edi], eax
    test bl, 2
    jz .a
    mov eax, [REGS + 8]                 ; equal operands, or one apart
    test bl, 4
    jz .e
    dec eax
.e: mov [edi], eax
.a: movzx eax, bl
    and eax, 1
    or eax, 0x46
    test bl, 8
    jz .f
    xor eax, 0x8D4                      ; the other flags the other way
.f: mov [V_FL], eax
    mov dword [V_CASE], 0
    ALLO edx, dword
    ALLO dx, word
    ALLO dl, byte
    inc ebx
    cmp ebx, 16
    jb near p1

; ---- 2, 3, 5 ----
%macro JINC 1                           ; a short jump over an INC
    %1 short %%x
    inc eax
%%x:
%endmacro
%macro SEQ 1-*                          ; a sequence, first with NOPs, then as it is
    call set2
    push dword [V_FL]
    popfd
%rep %0
    %1
    nop
    nop
    nop
%rotate 1
%endrep
    pushfd
    pushad
    mov edi, SAVA
    call get2
    call set2
    call set3
    push dword [V_FL]
    popfd
%rep %0
    %1
%rotate 1
%endrep
    pushfd
    pushad
    mov edi, SAVB
    call get2
    call chk2
%endmacro
    inc dword [V_PART]
p2: call part
    xor ebx, ebx                        ; BL the place, BH the turn
.l: movzx eax, bl
    movzx edi, word [CODEB + places + eax * 2]
    add edi, PAGE1
    mov [V_EDI], edi
    mov edi, REGS                       ; the registers, the memory, the carry
    mov ecx, 5
.r: call rand
    stosd
    dec ecx
    jnz .r
    mov edi, MEMI
    mov ecx, 20
.s: call rand
    stosd
    dec ecx
    jnz .s
    call rand
    and eax, FMASK
    or eax, 2
    mov [V_FL], eax
    mov dword [V_CASE], 0
    SEQ {add edx, [edi]}, {sbb ecx, ecx}, {mov [edi + 16], ecx}
    SEQ {add edx, [edi]}, {sbb ecx, ecx}, {mov [edi + 17], al}, {add ebp, esi}, {mov al, [edi + 32]}, {adc esi, [edi + ecx * 4 + 36]}
    SEQ {add edx, [edi]}, {sbb ecx, ecx}, {mov eax, [edi + ecx * 4 + 36]}
    SEQ {add edx, [edi]}, {sbb ecx, ecx}, {JINC jc}, {add eax, ecx}
    SEQ {add edx, [edi]}, {sbb ecx, ecx}, {JINC jnz}, {JINC js}
    SEQ {sub edx, [edi]}, {sbb ecx, ecx}, {and ecx, eax}, {add edx, ecx}
    SEQ {cmp edx, [edi]}, {sbb ecx, ecx}, {sbb ecx, -1}
    SEQ {cmp edx, [edi]}, {sbb eax, eax}, {neg eax}, {adc ebp, esi}
    SEQ {add edx, [edi]}, {sbb edx, edx}, {mov eax, edx}
    SEQ {add ecx, [edi]}, {sbb ecx, ecx}, {xor eax, ecx}
    SEQ {add cl, [edi]}, {sbb ecx, ecx}, {xor eax, ecx}
    SEQ {add ecx, [edi]}, {sbb cl, cl}, {mov eax, ecx}
    SEQ {add ecx, [edi]}, {sbb ch, ch}, {mov eax, ecx}
    SEQ {add dx, [edi]}, {sbb ax, ax}, {add edx, eax}
    SEQ {add dh, [edi]}, {sbb dl, dl}, {add ecx, edx}
    SEQ {adc edx, [edi]}, {sbb ecx, ecx}, {adc eax, [edi + 4]}, {sbb ebp, ebp}, {adc esi, [edi + 8]}
    SEQ {add edx, [edi]}, {sbb ecx, ecx}, {pushfd}, {pop eax}, {and eax, FMASK}
    SEQ {add edx, [edi]}, {sbb ecx, ecx}, {inc eax}, {adc esi, 0}
    SEQ {add edx, [edi]}, {sbb ecx, ecx}, {push ecx}, {pop eax}
    SEQ {add edx, [edi]}, {sbb ecx, ecx}, {lea eax, [ecx * 8 + esi]}, {setc cl}
    SEQ {add edx, [edi]}, {sbb ecx, ecx}, {add ecx, [edi + 4]}, {sbb esi, esi}, {mov [edi + 20], esi}
    SEQ {add edx, [edi]}, {mov eax, [edi + 4]}, {sbb ecx, ecx}, {add eax, ecx}
    SEQ {add edx, [edi]}, {sbb ecx, eax}, {sbb ecx, ecx}
    SEQ {sub edx, [edi]}, {sbb ecx, ecx}, {sbb eax, eax}, {sbb ebp, ebp}, {sbb esi, esi}
    SEQ {add edx, [edi]}, {sbb ecx, ecx}, {shl ecx, 3}, {rcl eax, 1}
    SEQ {add [edi], edx}, {sbb ecx, ecx}, {add eax, [edi]}, {sbb edx, edx}
    SEQ {mov eax, [edi + 4]}, {add eax, [edi]}, {sbb ecx, ecx}, {mov [edi + 24], cx}
    SEQ {and edx, [edi]}, {sbb ecx, ecx}, {JINC jz}, {adc eax, eax}
    SEQ {cmp [edi], edx}, {sbb ecx, ecx}, {cmp dword [edi + 4], 0x12345678}, {sbb ebp, ebp}
    SEQ {add edx, [edi]}, {sbb ecx, ecx}, {movzx eax, cl}, {cwde}, {add eax, 1}
    SEQ {stc}, {sbb ecx, ecx}, {add edx, [edi]}, {sbb ecx, ecx}, {clc}, {sbb eax, eax}
    SEQ {add edx, [edi]}, {sbb edi, edi}, {mov eax, [edi * 4 + MEMI + 8]}
    add bl, 2                           ; every other place, the others at the next turn
    cmp dword [V_PART], 2
    je .k
    add bl, 4                           ; (parts 3 and 5: one place in six)
.k: cmp bl, (placee - places) / 2
    jb near .l
    inc bh
    mov bl, bh
    cmp bh, 2
    jb near .l
    mov eax, [V_PART]                   ; part 2: no page absent, the lines by turns; part 3: the page absent; part 5: TF
    cmp al, 3
    je .p4
    ja near .p6
    inc dword [V_PART]
    jmp p2

; ---- 4 ----
.p4:
    inc dword [V_PART]
    call part
    xor ebx, ebx
p4: mov edi, VAR + 0x200                ; the steps: [0] the step of S's fraction, [4..] the source's, two cases as Quake has them
    call rand
    mov [edi], eax                      ; the fraction's step (T)
    call rand
    mov [edi + 4], eax                  ; the fraction's step (S)
    mov dword [edi + 12], 65            ; the pointer's step with T's carry (ECX = -1: the place before)
    mov dword [edi + 16], 1
    call rand
    mov ebp, eax                        ; S's fraction
    call rand
    mov edx, eax                        ; T's fraction
    mov esi, 0x00070000
    push ebx
    mov ebx, ebp
    mov ebp, [edi + 4]
    mov dword [edi + 40], 400
.q: add edx, [edi]
    sbb ecx, ecx
    mov [edi + 32], al
    add ebx, ebp
    mov al, [edi + 33]
    adc esi, [edi + ecx * 4 + 16]
    dec dword [edi + 40]
    jnz .q
    mov [SAVA], esi
    mov [SAVA + 4], ebx
    mov [SAVA + 8], edx
    pop ebx
    mov eax, [SAVA + 8]                 ; the steps undone, the last one first: a borrow is the carry of that step
    mov ecx, 400
    mov esi, 0x00070000
    mov ebp, [SAVA + 4]
.u: cmp eax, [edi]
    setb dl
    sub eax, [edi]
    movzx edx, dl
    neg edx
    add esi, [edi + edx * 4 + 16]
    cmp ebp, [edi + 4]
    setb dl
    sub ebp, [edi + 4]
    movzx edx, dl
    add esi, edx
    dec ecx
    jnz .u
    mov eax, [SAVA]
    mov edx, esi
    cmp eax, edx
    jne near bad
    inc dword [V_N]
    inc ebx
    cmp ebx, 4
    jb near p4
    inc dword [V_PART]                  ; 5
    jmp p2
p2.p6:
    inc dword [V_PART]
    mov eax, [V_N]
    out DATA_PORT, eax
    mov eax, [V_PART]
    out DATA_PORT, eax
    mov eax, [V_PF]
    out DATA_PORT, eax
    mov eax, [V_DB]
    out DATA_PORT, eax
    mov al, 0x01
    out STATUS_PORT, al
    hlt

part:                                   ; the part's number to port E4
    mov eax, [V_PART]
    out DATA_PORT, eax
    ret
rand:
    imul eax, [V_RND], 1664525
    add eax, 1013904223
    mov [V_RND], eax
    rol eax, 13
    ret

set1:                                   ; EDX, ECX; the flags behind the return address
    pop eax
    mov edx, [REGS + 8]
    mov ecx, 0x5A3C96E1
    push dword [V_FL]
    jmp eax
chk1:                                   ; ESI the flags of the ALU instruction alone, EBP those behind the SBB, ECX its register
    inc dword [V_N]
    inc dword [V_CASE]
    and esi, 1
    mov eax, 0x44
    jz .z
    mov eax, 0x95
.z: neg esi                             ; the expected flags, the expected register
    and ebp, FMASK
    cmp ebp, eax
    jne .b
    mov eax, [V_MASK]
    and esi, eax
    not eax
    and eax, 0x5A3C96E1
    or eax, esi
    mov edx, eax
    mov eax, ecx
    cmp eax, edx
    jne near bad
    ret
.b: mov edx, eax
    mov eax, ebp
    jmp bad

set2:                                   ; the memory and the registers (EBX stays)
    mov edi, [V_EDI]
    mov esi, MEMI
    mov ecx, 20
    rep movsd
    mov edi, [V_EDI]
    mov eax, [REGS]
    mov ecx, [REGS + 4]
    mov edx, [REGS + 8]
    mov ebp, [REGS + 12]
    mov esi, [REGS + 16]
    ret
set3:                                   ; before the sequence without NOPs: the operand's lines out of the L1, its page absent, TF
    push eax
    push ecx
    push edx
    mov eax, [V_PART]
    cmp al, 2
    jne .p
    test bh, 1
    jz .x
    mov eax, EVICT                      ; five other lines of each set of the operand's 112 bytes: the L1 has four ways of 4 KB
    mov edx, edi
    and edx, 0xFF0
    add eax, edx
    mov edx, 5
.o: mov ecx, 7
.i: push dword [eax]
    add esp, 4
    add eax, 16
    dec ecx
    jnz .i
    add eax, 0x1000 - 7 * 16
    dec edx
    jnz .o
    jmp .x
.p: cmp al, 3
    ja .t
    mov dword [PTAB + 0x60 * 4], 0x00058006
    test bh, 1
    jz .c
    mov dword [PTAB + 0x61 * 4], 0x0005B006
.c: mov eax, cr3
    mov cr3, eax
    jmp .x
.t: or dword [V_FL], 0x100
.x: pop edx
    pop ecx
    pop eax
    ret
get2:                                   ; the state on the stack (PUSHAD, PUSHFD) and the memory, to EDI
    and dword [V_FL], ~0x100
    push dword 2
    popfd                               ; (TF off)
    pop dword [V_RET]
    mov ecx, 9
.a: pop eax
    stosd
    dec ecx
    jnz .a
    and dword [edi - 4], FMASK
    mov dword [edi - 24], 0             ; (PUSHAD's ESP)
    mov esi, [V_EDI]
    mov ecx, 20
    rep movsd
    jmp [V_RET]
chk2:
    inc dword [V_N]
    inc dword [V_CASE]
    mov esi, SAVA
    mov edi, SAVB
    mov ecx, 29
    repe cmpsd
    jne .b
    ret
.b: mov edx, [esi - 4]
    mov eax, [edi - 4]

bad:                                    ; EAX found, EDX expected
    push edx
    push eax
    mov eax, [V_PART]
    out DATA_PORT, eax
    mov eax, [V_CASE]
    out DATA_PORT, eax
    mov eax, ebx
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

vdb:
    inc dword [V_DB]
    push eax
    xor eax, eax
    mov dr6, eax
    pop eax
    iretd
vpf:                                    ; both pages present, then the instruction again
    push eax
    inc dword [V_PF]
    mov dword [PTAB + 0x60 * 4], 0x00058007
    mov dword [PTAB + 0x61 * 4], 0x0005B007
    mov eax, cr3
    mov cr3, eax
    pop eax
    add esp, 4
    iretd

align 4
places  dw 0x100, 0x104, 0x108, 0x10C, 0x101, 0x102, 0x103, 0x105, 0x106, 0x107, 0x109, 0x10A, 0x10B, 0x10D, 0x10E, 0x10F
        dw 0xFFC, 0xFFD, 0xFFE, 0xFFF, 0xFF0, 0xFF3, 0xFE0, 0xFD8
placee:
align 4
idtr    dw 15 * 8 - 1
        dd CODEB + idt
gdtr    dw 3 * 8 - 1
        dd CODEB + gdt
align 8
gdt     dq 0
        dw 0xFFFF, 0x0000, 0x9B01, 0x00CF
        dw 0xFFFF, 0x0000, 0x9300, 0x00CF
idt     dq 0
        dw vdb, 0x0008, 0x8E00, 0x0000
        times 12 dq 0
        dw vpf, 0x0008, 0x8E00, 0x0000
