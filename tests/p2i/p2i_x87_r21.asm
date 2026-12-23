; P2i Lab (R21): x87 loads that fpu64 writes back in S_CVTW at the end of their conversion (FILD m16,
; m32, m64, FBLD, FLD m32 of a denormal) and exact FST / FSTP m32 / m64 that it sends from S_RD0W;
; each case keeps the FPU busy with an FDIV, so that the next instructions queue behind it and, at
; Fast with every exception masked, each one is taken in the last state of the one before (the
; next instruction in S_CVTW reads the register written in that cycle); then the stack and status
; words are stored and compared with the values of a 486 x87. Also: FBLD of -0, a stack overflow
; on FILD (masked: the indefinite), a denormal FLD m32 with DE unmasked (pushed all the same),
; an integer operand of an arithmetic instruction (FIADD, which keeps S_RD0W).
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

    ; 1: FILD m16, then FADD ST(0), ST(1) (reads the value written in the cycle it is taken)
    fninit
    fld dword [c3]              ; 3
    fld dword [c7]              ; 7 3
    fdiv st0, st0               ; 1 3 (the FPU busy)
    fild word [w6]              ; 6 1 3
    fadd st0, st1               ; 7 1 3
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    add di, 12

    ; 2: FILD m64, then FLD ST(1)
    fninit
    fld dword [c2]              ; 2
    fld dword [c7]              ; 7 2
    fdiv st0, st0               ; 1 2
    fild qword [q9]             ; 9 1 2
    fld st1                     ; 1 9 1 2
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    fstp dword [di + 12]
    add di, 16

    ; 3: FILD m32, then an exact FST m32 of it, then FXCH ST(2)
    fninit
    fld dword [c4]              ; 4
    fld dword [c7]              ; 7 4
    fdiv st0, st0               ; 1 4
    fild dword [i5]             ; 5 1 4
    fst dword [di]              ; (5)
    fxch st2                    ; 4 1 5
    fstp dword [di + 4]
    fstp dword [di + 8]
    fstp dword [di + 12]
    add di, 16

    ; 4: FBLD of -0 and of 25
    fninit
    fld dword [c7]              ; 7
    fdiv st0, st0               ; 1
    fbld [bneg0]                ; -0 1
    fbld [b25]                  ; 25 -0 1
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    add di, 12

    ; 5: FILD on a full stack (masked: IE, SF, C1 = 1, the indefinite pushed)
    fninit
    fld dword [c1]
    fld dword [c1]
    fld dword [c1]
    fld dword [c1]
    fld dword [c1]
    fld dword [c1]
    fld dword [c1]
    fld dword [c7]
    fdiv st0, st0               ; eight registers full
    fild dword [i5]             ; overflow: the indefinite
    fnstsw ax
    and ax, 0x3A7F              ; TOP, C1, SF and the flags (not C0 C2 C3, ES, B)
    movzx eax, ax
    mov [di], eax
    fstp dword [di + 4]
    add di, 8

    ; 6: FLD m32 of a denormal (DE masked), then FLD ST(0)
    fninit
    fld dword [c7]              ; 7
    fdiv st0, st0               ; 1
    fld dword [den]             ; d 1
    fld st0                     ; d d 1
    fnstsw ax
    and ax, 0x3A7F
    movzx eax, ax
    mov [di], eax
    fstp dword [di + 4]
    fstp dword [di + 8]
    fstp dword [di + 12]
    add di, 16

    ; 7: FLD m32 of a denormal with DE unmasked: DE and ES, and the value is pushed (a real 80486 by the notes of Linux's x87 emulator,
    ;    and a real i5; until December 2026 nothing was pushed)
    fninit
    fldcw [cw_dm0]
    fld dword [c7]              ; 7
    fdiv st0, st0               ; 1
    fld dword [den]             ; d 1 (stops the next one)
    fnstsw ax
    and ax, 0x3A7F
    movzx eax, ax
    mov [di], eax
    fnclex
    fldcw [cw_def]
    fstp dword [di + 4]
    add di, 8

    ; 8: exact FST m64, then FXCH ST(1)
    fninit
    fld dword [c2]              ; 2
    fld dword [c7]              ; 7 2
    fdiv st0, st0               ; 1 2
    fst qword [di]              ; (1)
    fxch st1                    ; 2 1
    fstp dword [di + 8]
    fstp dword [di + 12]
    add di, 16

    ; 9: exact FSTP m32, then FILD m32 and FADDP
    fninit
    fld dword [c3]              ; 3
    fld dword [c7]              ; 7 3
    fdiv st0, st0               ; 1 3
    fstp dword [di]             ; 3
    fild dword [i5]             ; 5 3
    faddp st1, st0              ; 8
    fstp dword [di + 4]
    add di, 8

    ; 10: FIADD m32 (an integer operand: S_CVTW, then S_RD0W)
    fninit
    fld dword [c7]              ; 7
    fdiv st0, st0               ; 1
    fiadd dword [i5]            ; 6
    fstp dword [di]
    add di, 4

    ; 11: FILD m32 twice in a row, then FADDP
    fninit
    fld dword [c7]              ; 7
    fdiv st0, st0               ; 1
    fild dword [i5]             ; 5 1
    fild dword [im3]            ; -3 5 1
    faddp st1, st0              ; 2 1
    fstp dword [di]
    fstp dword [di + 4]
    add di, 8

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
im3     dd -3
den     dd 0x00000001
q9      dq 9
w6      dw 6
cw_dm0  dw 0x037D
cw_def  dw 0x037F
bneg0   db 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x80
b25     db 0x25, 0, 0, 0, 0, 0, 0, 0, 0, 0
align 4
expect  dd 7.0, 1.0, 3.0                        ; 1
        dd 1.0, 9.0, 1.0, 2.0                   ; 2
        dd 5.0, 4.0, 1.0, 5.0                   ; 3
        dd 25.0, 0x80000000, 1.0                ; 4
        dd 0x3A41, 0xFFC00000                   ; 5
        dd 0x2802, 0x00000001, 0x00000001, 1.0  ; 6
        dd 0x3002, 0x00000001                   ; 7
        dd 0x00000000, 0x3FF00000, 2.0, 1.0     ; 8
        dd 1.0, 8.0                             ; 9
        dd 6.0                                  ; 10
        dd 2.0, 1.0                             ; 11
expect_end:
res     times 40 dd 0x55555555
