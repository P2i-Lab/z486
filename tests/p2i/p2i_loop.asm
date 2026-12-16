; p2i_loop.asm (P2i Lab, 2026-12-16): LOOP, JCXZ and JECXZ. The Fast core runs them on one word, as a Jcc whose condition is the
; count register (loop1: decoder.sv, hardwired_control.sv, z486.sv); LOOPE, LOOPNE and mixed sizes keep the 80386's routines.
;   1 each opcode (E0-E3) with each prefix (66, 67, both; F2 and F3 too), in 32-bit and in 16-bit code, on 24 counts around 0,
;     1, 10000h and 80000000h and on random ones: jump or not, the count register, the flags, against plain arithmetic
;   2 LOOP and JECXZ / JCXZ behind every kind of instruction that writes the count register (registers of 32, 16 and 8 bits, a
;     load, an ALU load, shifts, POP, LEA, XCHG, IMUL, SETcc, string instructions, microcode) and before what reads it (data,
;     address, shift count, the next LOOP), on both sides of the jump; the memory operand on 24 places, in the L1 or not:
;     every register, the flags and the memory against the same sequence with three NOPs behind each instruction
;   3 the same with the operand's page absent (#PF once, then the instruction again)
;   4 loops of one to five instructions written at 48 places around a page's end, one to four turns, and nested ones
;   5 the sequences of part 2 under the trap flag
;   6 a target beyond the code segment's limit, taken or not, for Jcc, LOOP and JECXZ; a target in an absent page; LOCK
; Port E4: each part's number as it begins; part 6's faults; at the end the number of checks, 7, the number of #PF, of traps,
; of #GP and of #UD; after a failure: the part, the case, the place, the word found, the one expected. Status port E0: 01
; pass, FF fail. +p2i_loop1_off must give the same words; +p2i_loop1_break=1, 2 and 4 must fail.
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
V_FL    equ VAR + 0x18                  ; the flags before the instruction or the sequence
V_EDI   equ VAR + 0x1C
V_GP    equ VAR + 0x20
V_UD    equ VAR + 0x24
V_CNT   equ VAR + 0x28                  ; the count
V_RET   equ VAR + 0x2C
V_KIND  equ VAR + 0x30
V_LEN   equ VAR + 0x34
REGS    equ VAR + 0x40                  ; what the sequence begins with: EAX ECX EDX EBP ESI
SAVA    equ VAR + 0x80                  ; the state behind the sequence with NOPs: PUSHAD, PUSHFD, then 80 bytes of memory
SAVB    equ VAR + 0x100                 ; and without
MEMI    equ VAR + 0x180                 ; the memory before: 80 bytes
PAGE1   equ 0x00060000                  ; two pages (frames 58h and 5Bh)
EVICT   equ 0x00068000
CODE2   equ 0x00050000                  ; loops written by the program, around 51000h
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
%macro ONE 2+                           ; the kind (bit 0 JCXZ, bit 1 LOOPE, bit 2 LOOPNE, bit 4 a count of 16 bits), the bytes before the displacement
    mov ecx, [dword V_CNT]
    push dword [dword V_FL]
    popfd
    db %2, %%t - %%n
%%n:
    mov edx, 0
    jmp short %%e
    times 3 inc edx
%%t:
    mov edx, 1
%%e:
    pushfd
    pop esi
    mov dword [dword V_KIND], %1
    call dword 0x08:chk1f
%endmacro
    inc dword [V_PART]
    call part
    xor ebx, ebx
p1: cmp bl, (countse - counts) / 4
    jae .r
    mov eax, [CODEB + counts + ebx * 4]
    jmp .c
.r: call rand
    test bl, 1
    jz .c
    and eax, 0x00010001
.c: mov [V_CNT], eax
    mov dword [V_CASE], 0
    mov edx, 2
.f: mov dword [V_FL], 0x8D7 ^ 0x40
    cmp edx, 2
    je .g
    mov dword [V_FL], 0x42
.g: push edx
    ONE 0x00, 0xE2
    ONE 0x01, 0xE3
    ONE 0x10, 0x67, 0xE2
    ONE 0x11, 0x67, 0xE3
    ONE 0x00, 0x66, 0xE2
    ONE 0x01, 0x66, 0xE3
    ONE 0x10, 0x66, 0x67, 0xE2
    ONE 0x11, 0x67, 0x66, 0xE3
    ONE 0x00, 0xF3, 0xE2
    ONE 0x01, 0xF2, 0xE3
    ONE 0x02, 0xE1
    ONE 0x04, 0xE0
    ONE 0x12, 0x67, 0xE1
    ONE 0x14, 0x67, 0xE0
    jmp dword 0x18:p16
p1.b:
    pop edx
    dec edx
    jnz near p1.f
    inc ebx
    cmp ebx, 40
    jb near p1
    jmp p2s

BITS 16
p16:
    ONE 0x10, 0xE2
    ONE 0x11, 0xE3
    ONE 0x00, 0x67, 0xE2
    ONE 0x01, 0x67, 0xE3
    ONE 0x10, 0x66, 0xE2
    ONE 0x11, 0x66, 0xE3
    ONE 0x00, 0x66, 0x67, 0xE2
    ONE 0x01, 0x67, 0x66, 0xE3
    ONE 0x12, 0xE1
    ONE 0x14, 0xE0
    ONE 0x10, 0x2E, 0xE2
    jmp dword 0x08:p1.b
BITS 32
align 4
counts  dd 0, 1, 2, 3, 0xFFFF, 0x10000, 0x10001, 0x10002, 0xFFFF0000, 0xFFFF0001, 0xFFFF0002, 0xFFFFFFFF, 0x7FFFFFFF, 0x80000000
        dd 0x80000001, 0x80000002, 0x100, 0x101, 0x8000, 0x8001, 0x00020000, 0x01000000, 0x01000001, 0x5A5A0001
countse:
chk1f:                                  ; ECX found, EDX the jump, ESI the flags
    call chk1
    retf
chk1:
    inc dword [V_N]
    inc dword [V_CASE]
    mov edi, 0xFFFFFFFF                 ; EDI the count's bits
    test byte [V_KIND], 0x10
    jz .m
    movzx edi, di
.m: mov eax, [V_CNT]                    ; EAX the count register expected, EBP the jump expected
    xor ebp, ebp
    test byte [V_KIND], 1
    jnz .z
    dec eax
    and eax, edi
    setnz byte [V_LEN]
    not edi
    and edi, [V_CNT]
    or eax, edi
    movzx ebp, byte [V_LEN]
    test byte [V_KIND], 6
    jz .t
    mov edi, [V_FL]                     ; LOOPE: ZF set too; LOOPNE: ZF clear
    shr edi, 6
    test byte [V_KIND], 4
    jz .e
    not edi
.e: and edi, 1
    and ebp, edi
    jmp .t
.z: test eax, edi
    setz byte [V_LEN]
    movzx ebp, byte [V_LEN]
.t: xchg eax, ecx
    xchg edx, ecx                       ; EAX the register found, EDX the one expected, ECX the jump found
    cmp eax, edx
    jne near bad
    mov eax, ecx
    mov edx, ebp
    cmp eax, edx
    jne near bad
    mov eax, esi
    and eax, FMASK
    mov edx, [V_FL]
    and edx, FMASK
    cmp eax, edx
    jne near bad
    ret

; ---- 2, 3, 5 ----
%macro GAP 0
%if GAPS
    nop
    nop
    nop
%endif
%endmacro
%macro LI 0-1+ inc eax                  ; a LOOP over one instruction
    loop %%x
    GAP
    %1
    GAP
%%x:
%endmacro
%macro ZI 0-1+ inc eax                  ; a JECXZ over one instruction
    jecxz %%x
    GAP
    %1
    GAP
%%x:
%endmacro
%macro LJ 0-1+ inc eax                  ; a LOOP with a count of 16 bits (66, 67)
    db 0x66, 0x67, 0xE2, %%x - %%n
%%n:
    GAP
    %1
    GAP
%%x:
%endmacro
%macro ZJ 0-1+ inc eax                  ; JCXZ
    db 0x66, 0x67, 0xE3, %%x - %%n
%%n:
    GAP
    %1
    GAP
%%x:
%endmacro
%macro JI 1-2+ inc eax                  ; a Jcc
    %1 short %%x
    GAP
    %2
    GAP
%%x:
%endmacro
%macro LB 0-1+ inc eax                  ; a LOOP back, twice at most
    jmp short %%s
%%b:
    %1
    GAP
    jmp short %%x
%%s:
    loop %%b
%%x:
%endmacro
%macro SEQ 1-*                          ; a sequence, first with NOPs, then as it is
    call set2
    push dword [V_FL]
    popfd
%assign GAPS 1
%rep %0
    %1
    GAP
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
%assign GAPS 0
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
%macro SEQ4 1+                          ; what writes the count register, then each of the four forms
    SEQ {%1}, {LI}
    SEQ {%1}, {ZI}
    SEQ {%1}, {LJ}
    SEQ {%1}, {ZJ}
%endmacro
p2s:
    inc dword [V_PART]
p2: call part
    xor ebx, ebx                        ; BL the place, BH the turn
.l: movzx eax, bl
    movzx edi, word [CODEB + places + eax * 2]
    add edi, PAGE1
    mov [V_EDI], edi
    mov edi, REGS                       ; the registers, the memory: mostly counts near 0 and 1
    mov ecx, 5
.r: call rand
    call small
    stosd
    dec ecx
    jnz .r
    mov edi, MEMI
    mov ecx, 20
.s: call rand
    cmp ecx, 16
    jb .u
    call small
.u: stosd
    dec ecx
    jnz .s
    call rand
    and eax, FMASK
    or eax, 2
    mov [V_FL], eax
    mov dword [V_CASE], 0
    SEQ4 {mov ecx, esi}
    SEQ4 {mov ecx, 1}
    SEQ4 {mov ecx, 0}
    SEQ4 {mov cx, 1}
    SEQ4 {mov cl, 1}
    SEQ4 {mov ch, 0}
    SEQ4 {mov cx, si}
    SEQ4 {inc ecx}
    SEQ4 {dec ecx}
    SEQ4 {dec cx}
    SEQ4 {and ecx, 1}
    SEQ4 {mov ecx, [edi]}
    SEQ4 {mov cx, [edi]}
    SEQ4 {mov cl, [edi]}
    SEQ4 {mov ch, [edi]}
    SEQ4 {movzx ecx, byte [edi]}
    SEQ4 {movsx ecx, word [edi]}
    SEQ4 {add ecx, [edi]}
    SEQ4 {and ecx, [edi]}
    SEQ4 {sub ecx, eax}
    SEQ4 {shl ecx, 16}
    SEQ4 {shr ecx, 16}
    SEQ4 {shr ecx, cl}
    SEQ4 {sar cx, 1}
    SEQ4 {rcl ecx, 1}
    SEQ4 {lea ecx, [esi + 1]}
    SEQ4 {lea ecx, [esi + eax * 2]}
    SEQ4 {xchg eax, ecx}
    SEQ4 {xchg ecx, [edi]}
    SEQ4 {imul ecx, esi}
    SEQ4 {imul ecx, [edi], 3}
    SEQ4 {setc cl}
    SEQ4 {xadd ecx, eax}
    SEQ4 {bswap ecx}
    SEQ4 {neg ecx}
    SEQ4 {not cx}
    SEQ4 {bsf ecx, eax}
    SEQ4 {mov ecx, ds}
    SEQ4 {cmpxchg ecx, esi}
    SEQ {push esi}, {pop ecx}, {LI}, {mov ebp, ecx}
    SEQ {push esi}, {pop ecx}, {ZI}, {mov ebp, ecx}
    SEQ {push dword [edi]}, {pop ecx}, {LJ}, {push ecx}, {pop ebp}
    SEQ {add edx, [edi]}, {sbb ecx, ecx}, {LI}, {ZI}
    SEQ {mov esi, MEMI}, {mov ecx, 2}, {rep movsb}, {LI}, {add ebp, ecx}
    SEQ {mov ecx, 3}, {rep stosd}, {ZI}, {add ebp, ecx}
    SEQ {mov edi, MEMI}, {mov esi, MEMI + 4}, {mov ecx, 4}, {repe cmpsd}, {LI}, {mov ebp, ecx}
    SEQ {LI}, {LI}, {LI}, {mov ebp, ecx}
    SEQ {LI}, {ZI}, {LJ}, {ZJ}, {lea ebp, [ecx * 4 + ecx]}
    SEQ {mov ecx, 2}, {LI}, {LI}, {ZI}, {mov ebp, ecx}
    SEQ {mov ecx, 3}, {LI}, {mov eax, [edi + ecx * 4]}, {LI}, {add eax, [edi + ecx * 4]}, {LI}, {add eax, [edi + ecx * 4]}
    SEQ {mov ecx, 2}, {LI {mov eax, [edi + ecx * 4]}}, {mov ebp, [edi + ecx * 8 + 4]}
    SEQ {mov ecx, 1}, {LI {mov eax, [edi + ecx * 4]}}, {mov ebp, [edi + ecx * 8 + 4]}
    SEQ {mov ecx, 1}, {LI {mov [edi + ecx * 4], eax}}, {mov [edi + ecx * 8 + 4], edx}
    SEQ {mov ecx, 0x10001}, {LJ {mov eax, ecx}}, {movzx ebp, cx}, {mov edx, [edi + ebp * 4 + 8]}
    SEQ {mov ecx, 0}, {ZI {mov eax, [edi + ecx * 4]}}, {mov ebp, [edi + ecx * 8 + 4]}
    SEQ {mov ecx, 2}, {ZI {mov eax, [edi + ecx * 4]}}, {mov ebp, [edi + ecx * 8 + 4]}
    SEQ {mov ecx, 6}, {LI}, {shl eax, cl}, {LI}, {ror edx, cl}
    SEQ {mov ecx, 1}, {LI {push ecx}}, {pop ebp}, {push ebp}
    SEQ {mov ecx, 4}, {LI}, {movzx ebp, cl}, {LI}, {mov dh, cl}, {LI}, {mov dl, ch}
    SEQ {cmp eax, esi}, {LI}, {JI jz}, {ZI}, {JI jc}, {JI js, {add edx, 5}}
    SEQ {sub eax, [edi]}, {LI}, {JI jnz}, {JI jo, {add edx, 5}}, {adc edx, 0}
    SEQ {shl eax, 3}, {LI}, {JI jc}, {JI jz, {add edx, 5}}, {adc edx, 0}
    SEQ {shr edx, 1}, {LI}, {adc eax, eax}, {rcr edx, 1}
    SEQ {imul eax, esi}, {LI}, {JI jc}, {adc edx, 0}
    SEQ {JI jz, {mov ecx, 1}}, {LI}, {JI jnz, {inc ecx}}, {LI}
    SEQ {inc dword [edi]}, {LI}, {JI jz}, {dec word [edi + 4]}, {ZI}, {JI jnz}
    SEQ {mov [edi], ecx}, {LI}, {mov ecx, [edi]}, {LI}, {mov [edi + 4], ecx}
    SEQ {mov [edi], ecx}, {mov ecx, [edi + 4]}, {LI {mov [edi + 4], ecx}}, {mov ecx, [edi + 4]}, {ZI}
    SEQ {mov eax, [edi + 4]}, {mov ecx, [edi]}, {LI}, {mov edx, [edi + 8]}, {add ecx, edx}
    SEQ {LB}, {mov ebp, ecx}, {LB {mov ecx, [edi]}}, {ZI}
    SEQ {LB {add eax, ecx}}, {LB {mov ecx, 1}}, {LI}
    SEQ {fild dword [edi]}, {LI}, {fistp dword [edi + 8]}, {LI}, {fwait}, {mov eax, [edi + 8]}
    SEQ {pushfd}, {pop eax}, {and eax, FMASK}, {LI}, {pushfd}, {pop edx}, {and edx, FMASK}
    SEQ {call .q}, {mov ebp, ecx}, {LI}
    add bl, 5                           ; part 2: one place in five, the next ones at the next turn
    cmp dword [V_PART], 2
    je .k
    add bl, 16                          ; (parts 3 and 5: one place in 21)
.k: cmp bl, (placee - places) / 2
    jb near .l
    inc bh
    mov bl, bh
    cmp bh, 1
    jb near .l
    mov eax, [V_PART]
    cmp al, 3
    je near p4
    ja near p6
    inc dword [V_PART]
    jmp p2
.q: loop .q1                            ; a routine that ends in a RET behind a LOOP, taken or not
    ret
.q1:
    inc edx
    ret

; ---- 4 ----
p4: inc dword [V_PART]
    call part
    xor ebx, ebx                        ; BL the place, BH the kind
.l: movzx eax, bh
    mov esi, [CODEB + bodies + eax * 8] ; the loop's bytes to CODE2 + 0FD8h + BL
    mov ecx, [CODEB + bodies + eax * 8 + 4]
    movzx edi, bl
    add edi, CODE2 + 0xFD8
    mov ebp, edi
    rep movsb
    sub ebp, CODEB
    mov dword [V_CASE], 1
.n: mov ecx, [V_CASE]
    xor eax, eax
    mov edi, VAR + 0x200
    mov dword [edi], 0
    mov edx, ecx
    call ebp
    inc dword [V_N]
    mov edx, ecx                        ; ECX = 0, EAX = the number of turns
    mov ecx, eax
    mov eax, edx
    xor edx, edx
    cmp eax, edx
    jne near bad
    mov eax, ecx
    mov edx, [V_CASE]
    cmp eax, edx
    jne near bad
    inc dword [V_CASE]
    cmp dword [V_CASE], 5
    jb .n
    inc bl
    cmp bl, 48
    jb .l
    mov bl, 0
    inc bh
    cmp bh, (bodiese - bodies) / 8
    jb .l
    mov edx, 5                          ; nested loops
    xor eax, eax
.o: mov ecx, edx
    push ecx
.i: push ecx
    mov ecx, 3
.j: inc eax
    loop .j
    pop ecx
    loop .i
    pop ecx
    mov edx, ecx
    dec edx
    jnz .o
    mov edx, 3 * 15
    cmp eax, edx
    jne near bad
    inc dword [V_PART]
    jmp p2

bo0: inc eax
    loop bo0
    ret
bo1: loop bo1                           ; the delay loop
    mov eax, edx
    ret
bo2: jecxz .o
    inc eax
    dec ecx
    jmp short bo2
.o: ret
bo3: add dword [edi], 1
    mov eax, [edi]
    loop bo3
    ret
bo4: mov eax, [edi]
    lea eax, [eax + 1]
    mov [edi], eax
    test al, al
    jz .x
.x: loop bo4
    ret
bo5: inc eax
    push ecx
    mov ecx, 1
    loop .x
    mov ecx, 2
.y: loop .y
    jecxz .z
.x: add eax, 100
.z: pop ecx
    loop bo5
    ret
bo6: dec ecx                            ; the last turn's LOOP is not reached
    jecxz .o
    inc ecx
    inc eax
    loop bo6
    ret
.o: inc eax
    ret
boe:
align 4
bodies  dd CODEB + bo0, bo1 - bo0, CODEB + bo1, bo2 - bo1, CODEB + bo2, bo3 - bo2, CODEB + bo3, bo4 - bo3
        dd CODEB + bo4, bo5 - bo4, CODEB + bo5, bo6 - bo5, CODEB + bo6, boe - bo6
bodiese:

; ---- 6 ----
p6: inc dword [V_PART]
    call part
    xor ebx, ebx
.l: mov eax, [CODEB + lcase + ebx * 8]
    mov [CODEB + lseg + 0x10], ax
    mov ecx, [CODEB + lcase + ebx * 8 + 4]
    mov [V_EDI], esp
    push dword 0x8D6
    popfd
    jmp dword 0x20:0x10
p6.r:                                                   ; not taken, or the handler: ECX as it is, EAX the saved EIP or 0
    push eax
    mov eax, ecx
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    inc ebx
    cmp ebx, (lcasee - lcase) / 8
    jb p6.l
    mov esi, CODEB + pg0                                ; a LOOP into an absent page
    mov edi, CODE2 + 0xFF0
    mov ecx, pg1 - pg0
    rep movsb
    xor ebx, ebx
.p: mov dword [PTAB + 0x51 * 4], 0x00051006
    mov eax, cr3
    mov cr3, eax
    mov ecx, 2
    xor eax, eax
    call CODE2 + 0xFF0 - CODEB
    shl eax, 8
    or eax, ecx
    out DATA_PORT, eax
    inc ebx
    cmp ebx, 3
    jb .p
    mov ecx, 3
    db 0xF0, 0xE2, 0x00                                 ; LOCK LOOP, LOCK JECXZ
    db 0xF0, 0xE3, 0x00
    mov eax, ecx
    out DATA_PORT, eax
    inc dword [V_PART]
    mov eax, [V_N]
    out DATA_PORT, eax
    mov eax, [V_PART]
    out DATA_PORT, eax
    mov eax, [V_PF]
    out DATA_PORT, eax
    mov eax, [V_DB]
    out DATA_PORT, eax
    mov eax, [V_GP]
    out DATA_PORT, eax
    mov eax, [V_UD]
    out DATA_PORT, eax
    mov al, 0x01
    out STATUS_PORT, al
    hlt
pg0: inc eax                                            ; (16 bytes before the page's end)
    loop .t
    ret
    times 14 nop
.t: inc eax
    inc eax
    ret
pg1:
align 4
lcase   dd 0x40E2, 1, 0x40E2, 2, 0x40E3, 1, 0x40E3, 0, 0x4072, 5, 0x4073, 5, 0x40EB, 5, 0xE0E2, 2, 0xE0E2, 1, 0x40E2, 0, 0x10E2, 2, 0x0CE2, 7
lcasee:
align 32
lseg:                                                   ; the short code segment (limit 1Fh): its instruction under test at 10h
    times 0x12 nop
    xor eax, eax
    jmp dword 0x08:p6.r
    times 0x20 nop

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
small:                                  ; three times in four a count near 0 and 1
    push edx
    mov edx, eax
    and edx, 31
    cmp edx, 24
    jae .n
    mov eax, [CODEB + counts + edx * 4]
.n: pop edx
    ret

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
    mov esp, 0x0002F000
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
vud:                                    ; over the three bytes of the instruction
    inc dword [V_UD]
    add dword [esp], 3
    iretd
vgp:                                    ; part 6 only: the saved EIP and the count register
    inc dword [V_GP]
    pop eax
    cmp eax, 0
    jne bad
    pop eax
    mov esp, [V_EDI]
    jmp p6.r
vpf:                                    ; the pages present, then the instruction again
    push eax
    inc dword [V_PF]
    mov eax, cr2
    shr eax, 12
    cmp eax, 0x60
    je .k
    cmp eax, 0x61
    je .k
    mov edx, 0x51
    cmp eax, edx
    jne near bad
.k:
    mov dword [PTAB + 0x60 * 4], 0x00058007
    mov dword [PTAB + 0x61 * 4], 0x0005B007
    mov dword [PTAB + 0x51 * 4], 0x00051007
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
gdtr    dw 5 * 8 - 1
        dd CODEB + gdt
align 8
gdt     dq 0
        dw 0xFFFF, 0x0000, 0x9B01, 0x00CF
        dw 0xFFFF, 0x0000, 0x9300, 0x00CF
        dw 0xFFFF, 0x0000, 0x9B01, 0x0000       ; 18h: 16-bit code
        dw 0x001F, lseg, 0x9B01, 0x0040         ; 20h: 32 bytes of 32-bit code
idt     dq 0
        dw vdb, 0x0008, 0x8E00, 0x0000
        times 4 dq 0
        dw vud, 0x0008, 0x8E00, 0x0000
        times 6 dq 0
        dw vgp, 0x0008, 0x8E00, 0x0000
        dw vpf, 0x0008, 0x8E00, 0x0000
