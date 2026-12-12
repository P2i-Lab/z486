; p2i_m64x.asm (P2i Lab, 2026-12-11, characterisation; the check of the Fast core's m64x: an x87 m64 load reads its two
; double words at once when the operand is aligned, its high dword in the same page and the segment has room for the 8 bytes,
; else the low one first and the high one after IND += 4 as before): every m64 load form (FLD m64, FADD, FMUL, FCOM, FCOMP,
; FSUB, FSUBR, FDIV, FDIVR m64) on an operand at 8 offsets in a block (0, 4, 8: one line; 12: the high dword in the next line;
; 1, 3, 6, 13: misaligned), in three cache states (both lines in the L1; neither: the low dword misses; the first line only:
; for offsets 9 to 15 the high dword misses), under 037Fh; then the FPU busy with a division before the load under 133Ah
; (IE and ZE unmasked: the load waits for the FPU, its read done or missing), an error pending before the load (a division
; by zero under 133Ah: the load falls back to the 80386 routine, which raises #MF), special operands (signaling NaN, zero
; divisor, denormal, infinity), compares with an equal number (FCOMP: C3), and chains of m64 loads back to back. Every case
; takes a new 32-byte block, never read before (the L1 writes through with no allocation: the block's lines are out of the
; L1 until the case reads them). Port E4 gets, per case: AX (5A5Ah); the fault count right after the case (low byte) and
; after an FWAIT (high byte); the status word the #MF handler saw last (0: none); the status and tag words after the case
; (FNSTENV, which then masks every exception); ST(0) and ST(1) as doubles (FSTP m64, four words each; an empty register
; gives the indefinite NaN). The operand's low and high dwords differ in every value but zero: a load that takes one for
; the other (+p2i_m64x_break) changes the words; so does +p2i_m64x_nokill (B39's RNI not voided: every load whose low
; dword came alone is lost, the first m64x build's bug). Coverage: data_access's "m64x coverage" line (wide reads, both
; hit, low dword missed, high dword missed) must count each kind.
BITS 16
org 0
STATUS_PORT equ 0xE0
OUT_PORT    equ 0xE4
BLK0        equ 0x8000                       ; the first block; 32 bytes each, up to 0xC000
start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0xFFF0
    push es
    xor ax, ax
    mov es, ax
    mov word [es:16 * 4], fpu_fault
    mov ax, cs
    mov word [es:16 * 4 + 2], ax
    pop es
    mov eax, cr0
    or eax, 0x20                             ; NE: vector 16
    mov cr0, eax
    mov word [blkp], BLK0
    jmp cases

; BX = the operand's offset in the block, DX = the double to put there, AL = the cache state (0 both lines in the L1,
; 1 neither, 2 the operand's first line only); then FNINIT, the case's control word, ST(0) = 3, counters cleared; DI = the
; operand's address
prep:
    mov [cst], al
    mov di, [blkp]
    add word [blkp], 32
    push di
    mov cx, 16
    mov ax, 0xA5A5
    rep stosw
    pop di
    add di, bx
    push di
    mov si, dx
    mov cx, 8
    rep movsb
    pop di
    cmp byte [cst], 1
    je .go
    mov al, [di]                             ; the operand's first line into the L1
    cmp byte [cst], 2
    je .go
    mov al, [di + 7]                         ; and its last one
.go:
    fninit
    fldcw word [cwcase]
    mov byte [fault_seen], 0
    mov word [sw_seen], 0
    fld dword [r3]
    mov ax, 0x5A5A
    ret

; after a case: what it left (see the head of the file); FNINIT
rec:
    mov [axs], ax
    mov al, [fault_seen]
    fwait
    mov ah, [fault_seen]
    mov bx, ax
    mov ax, [axs]
    out OUT_PORT, ax
    mov ax, bx
    out OUT_PORT, ax
    mov ax, [sw_seen]
    out OUT_PORT, ax
    fnstenv [env]
    mov ax, [env + 2]
    out OUT_PORT, ax
    mov ax, [env + 4]
    out OUT_PORT, ax
    call outd
    call outd
    fninit
    ret
outd:                                        ; ST(0) as a double, popped
    fstp qword [fv]
    mov si, fv
    mov cx, 4
.o: lodsw
    out OUT_PORT, ax
    loop .o
    ret

%macro CASE 4-5                              ; offset, source double, cache state, instruction(s) ([di]: the operand)
    mov bx, %1
    mov dx, %2
    mov al, %3
    call prep
    %4
%if %0 == 5
    %5
%endif
    call rec
%endmacro
%macro BUSY 4                                ; the same with a division running in the FPU before the instruction
    mov bx, %1
    mov dx, %2
    mov al, %3
    call prep
    fdiv dword [r7]
    %4
    call rec
%endmacro
%macro ERRP 4                                ; the same after a division by zero (ZE unmasked under 133Ah: an error pending)
    mov bx, %1
    mov dx, %2
    mov al, %3
    call prep
    fdiv dword [z32]
    %4
    call rec
%endmacro
%macro FORMS9 3                              ; offset, source, state: every m64 load form
    CASE %1, %2, %3, {fld qword [di]}
    CASE %1, %2, %3, {fadd qword [di]}
    CASE %1, %2, %3, {fmul qword [di]}
    CASE %1, %2, %3, {fcom qword [di]}
    CASE %1, %2, %3, {fcomp qword [di]}
    CASE %1, %2, %3, {fsub qword [di]}
    CASE %1, %2, %3, {fsubr qword [di]}
    CASE %1, %2, %3, {fdiv qword [di]}
    CASE %1, %2, %3, {fdivr qword [di]}
%endmacro
%macro STATES3 1                             ; offset
    FORMS9 %1, dsrc, 0
    FORMS9 %1, dsrc, 1
    FORMS9 %1, dsrc, 2
%endmacro
%macro BUSY4 2                               ; offset, state
    BUSY %1, dsrc, %2, {fld qword [di]}
    BUSY %1, dsrc, %2, {fmul qword [di]}
    BUSY %1, dsrc, %2, {fadd qword [di]}
    BUSY %1, dsrc, %2, {fcomp qword [di]}
%endmacro
%macro ERR2 2                                ; offset, state
    ERRP %1, dsrc, %2, {fld qword [di]}
    ERRP %1, dsrc, %2, {fmul qword [di]}
%endmacro
%macro SPECIAL 2                             ; offset, state
    CASE %1, dsnan, %2, {fadd qword [di]}
    CASE %1, dsnan, %2, {fld qword [di]}
    CASE %1, dzero, %2, {fdiv qword [di]}
    CASE %1, dden, %2, {fmul qword [di]}
    CASE %1, dinf, %2, {fsubr qword [di]}
    CASE %1, dsrc, %2, {fld qword [dsrc]}, {fcomp qword [di]}
%endmacro

cases:
    mov word [cwcase], 0x037F
    STATES3 0
    STATES3 4
    STATES3 8
    STATES3 12
    STATES3 1
    STATES3 3
    STATES3 6
    STATES3 13
    mov word [cwcase], 0x133A
    BUSY4 0, 0
    BUSY4 0, 1
    BUSY4 12, 0
    BUSY4 12, 1
    BUSY4 12, 2
    BUSY4 4, 1
    BUSY4 13, 0
    BUSY4 13, 2
    ERR2 0, 0
    ERR2 0, 1
    ERR2 12, 2
    ERR2 13, 0
    SPECIAL 0, 0
    SPECIAL 0, 1
    SPECIAL 12, 0
    SPECIAL 12, 2
    SPECIAL 3, 0
    ; chains of m64 loads back to back (the operands in the L1), under 037Fh, under 133Ah, and after a division
    mov word [cwcase], 0x037F
    call chain
    call rec
    mov word [cwcase], 0x133A
    call chain
    call rec
    call chainb
    call rec
    mov al, 0x01
    mov dx, STATUS_PORT
    out dx, al
    hlt
    jmp $

chain:
    mov bx, 0
    mov dx, dsrc
    mov al, 0
    call prep
    mov al, [ch0]
    mov al, [ch0 + 16]
    mov al, [ch0 + 32]
    mov al, [ch0 + 48]
    fld qword [ch0]
    fmul qword [ch0 + 12]
    fadd qword [ch0 + 24]
    fdiv qword [ch0 + 36]
    fsubr qword [ch0]
    fld qword [ch0 + 24]
    fmul qword [di]
    fadd qword [ch0 + 12]
    fcomp qword [ch0 + 36]
    mov ax, 0x5A5A
    ret
chainb:
    mov bx, 0
    mov dx, dsrc
    mov al, 0
    call prep
    mov al, [ch0]
    mov al, [ch0 + 16]
    mov al, [ch0 + 32]
    mov al, [ch0 + 48]
    fdiv dword [r7]
    fmul qword [ch0 + 12]
    fld qword [ch0 + 36]
    fmul qword [ch0 + 24]
    faddp st1, st0
    fmul qword [ch0]
    mov ax, 0x5A5A
    ret

fpu_fault:
    inc byte [cs:fault_seen]
    fnstsw word [cs:sw_seen]
    fnclex
    iret

align 16
ch0:        dq 1.5000000000000002               ; +0: one line
            dd 0
            dq 2.7500000000000004               ; +12: the high dword in the next line
            dd 0
            dq -3.1250000000000004              ; +24
            dd 0
            dq 0.1                              ; +36
            times 20 db 0
dsrc:       dq 1.2345678901234567
dsnan:      dq 0x7FF0000000000001
dzero:      dq 0x0000000000000000
dden:       dq 0x000FFFFFFFFFFFFF
dinf:       dq 0x7FF0000000000000
fv:         dd 0, 0
r3:         dd 3.0
r7:         dd 7.0
z32:        dd 0.0
blkp:       dw 0
cwcase:     dw 0x037F
axs:        dw 0
sw_seen:    dw 0
env:        times 14 db 0
cst:        db 0
fault_seen: db 0
