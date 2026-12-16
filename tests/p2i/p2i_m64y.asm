; p2i_m64y.asm (P2i Lab, 2026-12-16): the x87's 64-bit memory operands, read by the Fast core in two overlapped probes of the
; L1, the first one at the load's issue (m64y: data_access.sv ucrd_xw_r, x87_unit.sv direct_iss_wide). Every operand holds
; two double words used nowhere else, and what the load gives is compared with them.
;   1 FLD, FMUL (by 1), FADD (to 0) and FILD m64 at 32 places of a line pair, with both of its lines in the L1, the low
;     double word's only, the high one's only, none
;   2 the operand just written: both double words, either order, one of the two, a byte, by FSTP m64, by FSTP m32, by REP STOSD
;   3 the last 12 bytes of a page whose next one lies in another frame: both present, the second or the first absent (#PF, once,
;     CR2 in the absent page, then the load again)
;   4 an operand that ends on the segment's last byte, and others that do not fit (#GP, once, then the load again)
;   5 sums of products like those of an MP3 decoder's synthesis, under three control words, against the same with the 64-bit
;     coefficients given as m80 numbers
;   6 the operand's address just computed or loaded; loads, stores and x87 instructions before it and behind it
;   7 the trap flag: one trap behind each instruction
; Port E4: the number of checks and the part after the last one (8); after a failure: the part, the case, the two double words
; found, the two expected. Status port E0: 01 pass, FF fail. +p2i_m64y_off must give the same words; +p2i_m64y_break=1 (part 1),
; 2 (parts 3 and 4) and 3 (part 1) must fail. +p2i_m64y_late: the second probe always in a cycle of its own.
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODEB   equ 0x00010000
PTAB    equ 0x00001000
VAR     equ 0x00030000
V_PART  equ VAR + 0x00
V_N     equ VAR + 0x04
V_BLK   equ VAR + 0x08                  ; the next block never read yet
V_RND   equ VAR + 0x0C
V_PF    equ VAR + 0x10                  ; #PF: how many, CR2
V_CR2   equ VAR + 0x14
V_GP    equ VAR + 0x18                  ; #GP: how many
V_DB    equ VAR + 0x1C                  ; #DB: how many
V_LO    equ VAR + 0x20
V_HI    equ VAR + 0x24
V_PTR   equ VAR + 0x28
V_I     equ VAR + 0x2C
TMP     equ VAR + 0x40
TMP2    equ VAR + 0x60
OTHER   equ VAR + 0x80
TAB     equ VAR + 0x100                 ; part 6: 16 doubles
COEF    equ VAR + 0x200                 ; part 5: 8 doubles, then the same as m80
COEFX   equ VAR + 0x240
SAMP    equ VAR + 0x300                 ; 8 singles
GLIM    equ 0x0003F3FF                  ; GS's limit
PLOW    equ 0x00060000                  ; part 3's two pages (frames 58h and 5Bh)
PHIGH   equ 0x00061000

start:
    mov esp, 0x0002F000
    cld
    lgdt [CODEB + gdtr]
    lidt [CODEB + idtr]
    mov ax, 0x18
    mov gs, ax
    mov eax, cr0
    or eax, 0x20
    mov cr0, eax
    xor eax, eax
    mov edi, VAR
    mov ecx, 0x100
    rep stosd
    mov dword [V_BLK], 0x00040000
    mov dword [V_RND], 0x1234567
    mov dword [PTAB + 0x60 * 4], 0x00058007
    mov dword [PTAB + 0x61 * 4], 0x0005B007
    mov eax, cr3
    mov cr3, eax
    fninit

; ---- 1 ----
    mov dword [V_PART], 1
    xor ebx, ebx                        ; BL the place, BH the lines in the L1 (bit 0 the low one's, bit 1 the high one's), then the form
p1: call block
    movzx eax, bl
    add edi, eax
    call value
    mov [edi], eax
    mov [edi + 4], edx
    test bh, 1
    jz .a
    mov al, [edi]
.a: test bh, 2
    jz .b
    mov al, [edi + 7]
.b: mov ecx, 12
.w: dec ecx
    jnz .w
    mov eax, ebx
    shr eax, 16
    cmp al, 1
    jb .f0
    je .f1
    cmp al, 3
    jb .f2
    fldz
    fadd qword [edi]
    jmp .st
.f0:
    fld qword [edi]
    jmp .st
.f1:
    fld1
    fmul qword [edi]
.st:
    fstp qword [TMP]
    jmp .c
.f2:
    fild qword [edi]
    fistp qword [TMP]
.c: call check
    inc bl
    cmp bl, 32
    jb p1
    xor bl, bl
    inc bh
    cmp bh, 4
    jb p1
    xor bh, bh
    add ebx, 0x10000
    cmp ebx, 0x40000
    jb p1

; ---- 2 ----
%macro FIN2 0                           ; behind what writes the operand at EDI (EAX, EDX the new value; both lines in the L1)
    fld qword [edi]
    fstp qword [TMP]
    call check
    inc ebx
%endmacro
    mov dword [V_PART], 2
    xor ebx, ebx
p2: call pre2
    mov [edi], eax
    mov [edi + 4], edx
    FIN2
    call pre2
    mov [edi + 4], edx
    mov [edi], eax
    FIN2
    call pre2
    mov [edi], eax
    mov [edi + 4], edx
    nop
    FIN2
    call pre2                           ; the high one only
    mov eax, [edi]
    mov [V_LO], eax
    mov [edi + 4], edx
    FIN2
    call pre2                           ; the low one only
    mov edx, [edi + 4]
    mov [V_HI], edx
    mov [edi], eax
    FIN2
    call pre2                           ; one byte of the high one
    mov eax, [edi]
    mov [V_LO], eax
    mov eax, [edi + 4]
    mov ah, dl
    mov [V_HI], eax
    mov [edi + 5], dl
    FIN2
    call pre2                           ; FSTP m64
    fld qword [V_LO]
    fstp qword [edi]
    FIN2
    call pre2                           ; FSTP m32 into the high one
    mov eax, [edi]
    mov [V_LO], eax
    fld1
    fstp dword [edi + 4]
    fld qword [edi]
    fstp qword [TMP]
    mov dword [V_HI], 0x3F800000
    call check
    inc ebx
    call pre2                           ; REP STOSD
    mov [V_HI], eax
    and eax, 0x3FFFFFFF
    or eax, 0x3F000000
    mov [V_LO], eax
    mov [V_HI], eax
    mov ebp, edi
    mov ecx, 2
    rep stosd
    mov edi, ebp
    fld qword [edi]
    fstp qword [TMP]
    call check
    inc ebx
    and ebx, 0xFFFFFF00
    add ebx, 0x100
    cmp ebx, 0x800
    jb near p2

; ---- 3 ----
    mov dword [V_PART], 3
    xor ebx, ebx                        ; BL the place in the last 12 bytes, BH the page that is absent (0 none, 1 the second, 2 the first), then
p3: mov dword [PTAB + 0x60 * 4], 0x00058007     ; bit 16: both lines in the L1 before
    mov dword [PTAB + 0x61 * 4], 0x0005B007
    mov eax, cr3
    mov cr3, eax
    mov edi, PLOW + 0xFF4
    movzx eax, bl
    add edi, eax
    call value
    mov [edi], eax
    mov [edi + 4], edx
    mov dword [0x00059000], 0x0BADF00D  ; what lies behind the first page's frame, and at the first page's start
    mov dword [PLOW], 0x0BADBEEF
    test ebx, 0x10000
    jz .n
    mov al, [edi]
    mov al, [edi + 7]
.n: cmp bh, 1
    jb .go
    ja .one
    mov dword [PTAB + 0x61 * 4], 0x0005B006
    jmp .fl
.one:
    mov dword [PTAB + 0x60 * 4], 0x00058006
.fl:
    mov eax, cr3
    mov cr3, eax
.go:
    mov dword [V_PF], 0
    fld1
    fmul qword [edi]
    fstp qword [TMP]
    call check
    xor edx, edx                        ; how many #PF: one when the absent page holds a byte of the operand
    cmp bh, 1
    jb .cnt
    ja .c2
    cmp bl, 5
    jb .cnt
.c2:
    inc edx
.cnt:
    mov eax, [V_PF]
    cmp eax, edx
    jne near bad2
    inc dword [V_N]
    test edx, edx
    jz .nx
    mov eax, [V_CR2]
    shr eax, 12
    mov edx, 0x62
    sub dl, bh
    cmp eax, edx
    jne near bad2
    inc dword [V_N]
.nx:
    inc bl
    cmp bl, 12
    jb near p3
    xor bl, bl
    inc bh
    cmp bh, 3
    jb near p3
    xor bh, bh
    add ebx, 0x10000
    cmp ebx, 0x20000
    jb near p3

; ---- 4 ----
    mov dword [V_PART], 4
    xor ebx, ebx                        ; BL the operand's bytes beyond the limit, BH: both lines in the L1 before
p4: mov ax, 0x18
    mov gs, ax
    movzx edi, bl
    add edi, GLIM - 7
    call value
    mov [edi], eax
    mov [edi + 4], edx
    test bh, 1
    jz .n
    mov al, [edi]
    mov al, [edi + 7]
.n: mov dword [V_GP], 0
    fldz
    fadd qword [gs:edi]
    fstp qword [TMP]
    call check
    xor edx, edx
    test bl, bl
    setnz dl
    mov eax, [V_GP]
    cmp eax, edx
    jne near bad2
    inc dword [V_N]
    inc bl
    cmp bl, 9
    jb p4
    xor bl, bl
    inc bh
    cmp bh, 2
    jb p4

; ---- 5 ----
    mov dword [V_PART], 5
    xor ebx, ebx
p5: mov ecx, 8                          ; the coefficients and the samples
    mov esi, COEF
    mov edi, COEFX
.m: call value
    mov [esi], eax
    mov [esi + 4], edx
    fld qword [esi]
    fstp tword [edi]
    call rand
    and eax, 0x83FFFFFF
    or eax, 0x3C000000
    mov [esi + SAMP - COEF], eax        ; (one of two double words is a sample)
    add esi, 8
    add edi, 16
    dec ecx
    jnz .m
    movzx eax, bl
    xor edx, edx
    mov ecx, 3
    div ecx
    fninit
    fldcw [CODEB + cws + edx * 2]
    mov esi, SAMP
    mov edi, COEF
    fld dword [esi]
    fmul qword [edi]
    fld dword [esi + 8]
    fmul qword [edi + 8]
    fld dword [esi + 16]
    fmul qword [edi + 16]
    fxch st2
    faddp st1, st0
    fld dword [esi + 24]
    fmul qword [edi + 24]
    fxch st2
    faddp st1, st0
    fld dword [esi + 32]
    fmul qword [edi + 32]
    fld dword [esi + 40]
    fmul qword [edi + 40]
    faddp st1, st0
    fxch st2
    faddp st1, st0
    fadd qword [edi + 48]
    fsub qword [edi + 56]
    faddp st1, st0
    fstp tword [TMP]
    mov edi, COEFX
    fld dword [esi]
    fld tword [edi]
    fmulp st1, st0
    fld dword [esi + 8]
    fld tword [edi + 16]
    fmulp st1, st0
    fld dword [esi + 16]
    fld tword [edi + 32]
    fmulp st1, st0
    fxch st2
    faddp st1, st0
    fld dword [esi + 24]
    fld tword [edi + 48]
    fmulp st1, st0
    fxch st2
    faddp st1, st0
    fld dword [esi + 32]
    fld tword [edi + 64]
    fmulp st1, st0
    fld dword [esi + 40]
    fld tword [edi + 80]
    fmulp st1, st0
    faddp st1, st0
    fxch st2
    faddp st1, st0
    fld tword [edi + 96]
    faddp st1, st0
    fld tword [edi + 112]
    fsubp st1, st0
    faddp st1, st0
    fstp tword [TMP2]
    mov eax, [TMP2]
    mov [V_LO], eax
    mov eax, [TMP2 + 4]
    mov [V_HI], eax
    call check
    movzx eax, word [TMP + 8]
    movzx edx, word [TMP2 + 8]
    cmp eax, edx
    jne near bad2
    inc dword [V_N]
    inc bl
    cmp bl, 120
    jb near p5
    fninit

; ---- 6 ----
%macro SEQB 1                           ; the operand's number in the table; then the instructions, which leave it in ST(0) (ESI = TAB)
    mov eax, [TAB + 8 * %1]
    mov edx, [TAB + 8 * %1 + 4]
    mov [V_LO], eax
    mov [V_HI], edx
    mov esi, TAB
    mov ecx, 2
%endmacro
%macro SEQE 0
    fstp qword [TMP]
    call check
    inc ebx
%endmacro
    mov dword [V_PART], 6
    xor ebx, ebx
p6: mov ecx, 16
    mov edi, TAB
.m: call value
    mov [edi], eax
    mov [edi + 4], edx
    add edi, 8
    dec ecx
    jnz .m
    mov dword [V_PTR], TAB + 24
    SEQB 3
    mov esi, [V_PTR]
    fld qword [esi]
    SEQE
    SEQB 1
    add esi, 8
    fld qword [esi]
    SEQE
    SEQB 4
    push eax
    fld qword [esi + 32]
    pop eax
    SEQE
    SEQB 5
    mov [OTHER], eax
    fld qword [esi + 40]
    SEQE
    SEQB 6
    mov eax, [esi + 48]
    fld qword [esi + 48]
    SEQE
    SEQB 7
    mov eax, [esi + 4]
    mov edx, [esi + 60]
    fld qword [esi + 56]
    SEQE
    SEQB 8
    fld qword [esi + 64]
    mov eax, [esi + 72]
    mov [OTHER + 4], eax
    SEQE
    SEQB 9
    fld qword [esi + 64]
    fld qword [esi + 72]
    fxch st1
    fstp st0
    SEQE
    SEQB 10
    fld qword [esi + ecx * 8 + 64]
    SEQE
    SEQB 11
    fld1
    fdiv dword [CODEB + three]
    fstp st0
    fld1
    fmul qword [esi + 88]
    SEQE
    SEQB 12
    jmp short .j12
    nop
    nop
.j12:
    fld qword [esi + 96]
    SEQE
    SEQB 13
    lea edi, [esi + 104]
    fld qword [edi]
    add edi, 8
    SEQE
    SEQB 14
    cmp ecx, 2
    jne .k14
    fld qword [esi + 112]
.k14:
    dec ecx
    SEQE
    SEQB 15
    fldz
    fstp qword [OTHER + 8]
    fld qword [esi + 120]
    SEQE
    SEQB 2
    fldz
    fadd qword [esi + 16]
    fldz
    fmulp st1, st0
    fadd qword [esi + 16]
    SEQE
    SEQB 0
    fld qword [esi]
    fld st0
    fsub qword [esi]
    faddp st1, st0
    SEQE
    and ebx, 0xFFFFFF00
    add ebx, 0x100
    cmp ebx, 0x300
    jb near p6

; ---- 7 ----
    mov dword [V_PART], 7
    xor ebx, ebx
    mov edi, TAB
p7: mov eax, [edi]
    mov edx, [edi + 4]
    mov [V_LO], eax
    mov [V_HI], edx
    mov dword [V_DB], 0
    pushfd
    pop eax
    or ah, 1
    push eax
    popfd                               ; the trap comes behind the next one, then behind each
    fld qword [edi]
    fstp qword [OTHER + 16]
    fldz
    fadd qword [OTHER + 16]
    nop
    fstp qword [TMP]
    pushfd
    pop eax
    and ah, 0xFE
    push eax
    popfd
    call check
    mov eax, [V_DB]
    mov edx, 11                         ; (the last POPFD: TF was set when it began, its trap comes too)
    cmp eax, edx
    jne near bad2
    inc dword [V_N]
    add edi, 8
    inc ebx
    cmp bl, 16
    jb p7

    inc dword [V_PART]
    mov eax, [V_N]
    out DATA_PORT, eax
    mov eax, [V_PART]
    out DATA_PORT, eax
    mov al, 0x01
    out STATUS_PORT, al
    hlt

rand:
    imul eax, [V_RND], 1664525
    add eax, 1013904223
    mov [V_RND], eax
    ret
value:                                  ; EDX:EAX a positive double, not seen before; kept as what is expected
    call rand
    mov edx, eax
    call rand
    and edx, 0x01FFFFFF
    or edx, 0x3F000000
    mov [V_LO], eax
    mov [V_HI], edx
    ret
block:                                  ; EDI 64 bytes never read yet, filled
    mov edi, [V_BLK]
    add dword [V_BLK], 64
    push edi
    mov eax, 0xDEADBEEF
    mov ecx, 16
    rep stosd
    pop edi
    ret
pre2:                                   ; part 2's operand at EDI, both lines in the L1, and a new value in EDX:EAX
    call block
    movzx eax, bh
    movzx eax, byte [CODEB + places + eax]
    add edi, eax
    call value
    mov [edi], eax
    mov [edi + 4], edx
    mov al, [edi]
    mov al, [edi + 7]
    call value
    mov ecx, 12
.w: dec ecx
    jnz .w
    ret
check:                                  ; what came (TMP) against what was expected
    inc dword [V_N]
    mov eax, [TMP]
    cmp eax, [V_LO]
    jne bad
    mov eax, [TMP + 4]
    cmp eax, [V_HI]
    jne bad
    ret
bad2:                                   ; EAX found, EDX expected
    mov [TMP], eax
    mov [V_LO], edx
    mov dword [TMP + 4], 0xFFFFFFFF
    mov dword [V_HI], 0xFFFFFFFF
bad:
    mov eax, [V_PART]
    out DATA_PORT, eax
    mov eax, ebx
    out DATA_PORT, eax
    mov eax, [TMP]
    out DATA_PORT, eax
    mov eax, [TMP + 4]
    out DATA_PORT, eax
    mov eax, [V_LO]
    out DATA_PORT, eax
    mov eax, [V_HI]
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
vgp:                                    ; GS whole, then the instruction again
    push eax
    inc dword [V_GP]
    mov eax, 0x10
    mov gs, ax
    pop eax
    add esp, 4
    iretd
vpf:                                    ; both pages present, then the instruction again
    push eax
    inc dword [V_PF]
    mov eax, cr2
    mov [V_CR2], eax
    mov dword [PTAB + 0x60 * 4], 0x00058007
    mov dword [PTAB + 0x61 * 4], 0x0005B007
    mov eax, cr3
    mov cr3, eax
    pop eax
    add esp, 4
    iretd

align 4
three   dd 3.0
cws     dw 0x037F, 0x133A, 0x0C7F
places  db 0, 4, 8, 12, 3, 13, 24, 28
align 4
idtr    dw 15 * 8 - 1
        dd CODEB + idt
gdtr    dw 4 * 8 - 1
        dd CODEB + gdt
align 8
gdt     dq 0
        dw 0xFFFF, 0x0000, 0x9B01, 0x00CF
        dw 0xFFFF, 0x0000, 0x9300, 0x00CF
        dw GLIM & 0xFFFF, 0x0000, 0x9300, 0x0040 + (GLIM >> 16)
idt     dq 0
        dw vdb, 0x0008, 0x8E00, 0x0000
        times 11 dq 0
        dw vgp, 0x0008, 0x8E00, 0x0000
        dw vpf, 0x0008, 0x8E00, 0x0000
