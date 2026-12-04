; P2i Lab (R19): x87 instructions taken by fpu64 in the last state of the instruction before (at
; Fast, every exception masked): each case keeps the FPU busy with an FDIV, so that the next
; instructions queue behind it (the direct queue, the bridge, the CPU's held register form) and
; each one is taken in the last state of the one before; then the stack is stored and compared
; with the values of a real x87. The cases: a renaming FXCH taken after a pop (FADDP, FSTP ST(i),
; FCOMP, FCOMPP) or a push (FLD m32, FLD ST(i), FILD m32), which must see the stack after them; an
; FXCH taken in the S_FIN of an FXCH; an instruction that reads the register written in the cycle
; it is taken (forwarding); a masked stack fault (the indefinite) followed by an FXCH.
; Status port E0: 01 pass, FF fail (port E4 then: the index of the first wrong double word, its
; value, low word first, then the expected value).

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7F0
    mov di, res

    ; 1: FSTP ST(0) and FADDP (pops), then FXCH ST(1)
    fninit
    fld dword [c1]              ; 1
    fld dword [c2]              ; 2 1
    fld dword [c3]              ; 3 2 1
    fld dword [c7]              ; 7 3 2 1
    fdiv st0, st0               ; 1 3 2 1 (the FPU busy)
    fstp st0                    ; 3 2 1
    faddp st1, st0              ; 5 1
    fxch st1                    ; 1 5
    fstp dword [di]
    fstp dword [di + 4]
    add di, 8

    ; 2: FLD m32 (push), then FXCH ST(2)
    fninit
    fld dword [c1]              ; 1
    fld dword [c2]              ; 2 1
    fld dword [c7]              ; 7 2 1
    fdiv st0, st0               ; 1 2 1
    fld dword [c4]              ; 4 1 2 1
    fxch st2                    ; 2 1 4 1
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    fstp dword [di + 12]
    add di, 16

    ; 3: FCOMP (pop), FXCH ST(2), FCOMPP (two pops), FXCH ST(1)
    fninit
    fld dword [c1]              ; 1
    fld dword [c2]              ; 2 1
    fld dword [c3]              ; 3 2 1
    fld dword [c4]              ; 4 3 2 1
    fld dword [c7]              ; 7 4 3 2 1
    fdiv st0, st0               ; 1 4 3 2 1
    fcomp st1                   ; 4 3 2 1
    fxch st2                    ; 2 3 4 1
    fcompp                      ; 4 1
    fxch st1                    ; 1 4
    fstp dword [di]
    fstp dword [di + 4]
    add di, 8

    ; 4: FLD ST(i) (push), then FXCH ST(2)
    fninit
    fld dword [c2]              ; 2
    fld dword [c3]              ; 3 2
    fld dword [c7]              ; 7 3 2
    fdiv st0, st0               ; 1 3 2
    fld st2                     ; 2 1 3 2
    fxch st2                    ; 3 1 2 2
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    fstp dword [di + 12]
    add di, 16

    ; 5: FILD m32 (push), then FXCH ST(2)
    fninit
    fld dword [c3]              ; 3
    fld dword [c7]              ; 7 3
    fdiv st0, st0               ; 1 3
    fild dword [i5]             ; 5 1 3
    fxch st2                    ; 3 1 5
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    add di, 12

    ; 6: FSTP ST(1) (pop), then FXCH ST(2)
    fninit
    fld dword [c2]              ; 2
    fld dword [c3]              ; 3 2
    fld dword [c4]              ; 4 3 2
    fld dword [c7]              ; 7 4 3 2
    fdiv st0, st0               ; 1 4 3 2
    fstp st1                    ; 1 3 2
    fxch st2                    ; 2 3 1
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    add di, 12

    ; 7: results read in the cycle they are written, FXCH after FXCH, an operation after FXCH
    fninit
    fld dword [c2]              ; 2
    fld dword [c3]              ; 3 2
    fld dword [c7]              ; 7 3 2
    fdiv st0, st0               ; 1 3 2
    fmul st0, st1               ; 3 3 2
    fadd st0, st0               ; 6 3 2
    fxch st2                    ; 2 3 6
    fxch st1                    ; 3 2 6
    fsub st0, st2               ; -3 2 6
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    add di, 12

    ; 8: memory forms behind the FDIV: FLD m32, FMUL m32, FADD m32
    fninit
    fld dword [c7]              ; 7
    fdiv st0, st0               ; 1
    fld dword [c3]              ; 3 1
    fmul dword [c2]             ; 6 1
    fadd dword [c1]             ; 7 1
    fstp dword [di]
    fstp dword [di + 4]
    add di, 8

    ; 9: a masked stack fault (ST(5) empty: the indefinite in ST(0)), then FXCH ST(1); the
    ; status word (IE and SF)
    fninit
    fld dword [c1]              ; 1
    fld dword [c7]              ; 7 1
    fdiv st0, st0               ; 1 1
    fadd st0, st5               ; indefinite 1
    fxch st1                    ; 1 indefinite
    fnstsw ax
    and eax, 0x000000FF
    mov [di + 8], eax
    fstp dword [di]
    fstp dword [di + 4]
    add di, 12

    ; the comparison
    mov si, res
    mov bx, expect
    mov cx, (expect_end - expect) / 4
.c:
    mov eax, [si]
    cmp eax, [bx]
    jne fail
    add si, 4
    add bx, 4
    loop .c
    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

fail:
    mov dx, DATA_PORT
    mov ax, si
    sub ax, res
    shr ax, 2
    out dx, ax
    mov ax, [si]
    out dx, ax
    mov ax, [si + 2]
    out dx, ax
    mov ax, [bx]
    out dx, ax
    mov ax, [bx + 2]
    out dx, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

align 4
c1      dd 1.0
c2      dd 2.0
c3      dd 3.0
c4      dd 4.0
c7      dd 7.0
i5      dd 5
expect  dd 1.0, 5.0                     ; 1
        dd 2.0, 1.0, 4.0, 1.0           ; 2
        dd 1.0, 4.0                     ; 3
        dd 3.0, 1.0, 2.0, 2.0           ; 4
        dd 3.0, 1.0, 5.0                ; 5
        dd 2.0, 3.0, 1.0                ; 6
        dd -3.0, 2.0, 6.0               ; 7
        dd 7.0, 1.0                     ; 8
        dd 1.0, 0xFFC00000, 0x41        ; 9
expect_end:
res     times 32 dd 0x55555555
