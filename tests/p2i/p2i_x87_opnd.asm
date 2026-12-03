; P2i Lab (R15): the memory operand of the direct x87 loads goes to the FPU with its command (the
; direct queue of x87_control holds the whole operand, top-aligned, and fpu_core takes it in the
; command cycle; FLD m32 / m64 / m80 write back in their conversion cycle). 16-bit real-mode code;
; every operand crosses a double word.
;   1  behind FSQRT (the loads wait in the direct queue): FLD m32, FLD m64, FLD m80, FILD m32; the
;      four values come back bit for bit (FSTP m80), then the root
;   2  behind FSQRT: FADD, FMUL, FSUB, FDIVR m32 back to back: 2
;   3  behind FSQRT: FIADD m32, FMUL m64, FISUB m32, FADD m64 back to back: 42
;   4  FLDCW right behind a busy FPU, then FISTP under the new rounding; back to nearest
;   5  FLD m32 and FLD m64 of a signaling NaN: IE, the quiet NaN, bit for bit
;   6  FLD m32 onto a full stack: IE, SF, C1, the indefinite
;   7  FLD m32 and FLD m64 of a denormal: DE, the value normalized, bit for bit
;   8  FLD m32, m32, m64, m80, FILD m32, FADD m32 back to back, then FADDP: 63 (powers of two:
;      any operand taken twice or in the place of another gives another sum)
;   9  FLD then FSTP of the same format right behind (the store queued in the cycle after the
;      load's command): m32, m64, m80, FILD / FISTP m32: the same bytes
;   10 for k = 0..23: FLD m32, FMUL ST, k NOPs, then FADD / FMUL / FSUB / FDIVR m32 back to
;      back: 2 every time (the releases of the loads swept over the FPU's busy cycles)
;   11 for k = 0..23: FLD m64, k NOPs, FMUL m32, FADD m64, FIADD m32, FLD m80, FADDP: 108
; Status port E0: 01 pass, FF fail with the case number (and k for 10, 11 in the high byte) in
; the data port E4.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

%macro EXPECT 1             ; FISTP of ST0 must give this integer
    fistp dword [res]
    cmp dword [res], %1
    jne fail
%endmacro

%macro CHECK80 1            ; FSTP m80 of ST0 must give the ten bytes at %1
    fstp tword [out80]
    mov si, out80
    mov di, %1
    mov cx, 10
    repe cmpsb
    jne fail
%endmacro

%macro SAME 3               ; the %3 bytes at %1 and at %2 are equal
    mov si, %1
    mov di, %2
    mov cx, %3
    repe cmpsb
    jne fail
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7F0
    fninit

    mov bx, 1
    fld dword [f16]
    fsqrt
    fld dword [v32]
    fld qword [v64]
    fld tword [v80]
    fild dword [vi32]
    CHECK80 e_ai32
    CHECK80 v80
    CHECK80 e_a64
    CHECK80 e_a32
    EXPECT 4

    mov bx, 2
    fld dword [f16]
    fsqrt
    fadd dword [f6]
    fmul dword [f3]
    fsub dword [f2]
    fdivr dword [f56]
    EXPECT 2

    mov bx, 3
    fild dword [i100]
    fsqrt
    fiadd dword [i5]
    fmul qword [d4]
    fisub dword [i20]
    fadd qword [d2]
    EXPECT 42

    mov bx, 4
    fld dword [fm2_5]
    fld dword [f16]
    fsqrt
    fstp st0
    fldcw [cw_down]
    fistp dword [res]
    cmp dword [res], -3
    jne fail
    fldcw [cw_near]
    fld dword [f2_5]
    EXPECT 2

    mov bx, 5
    fnclex
    fld dword [snan32]
    fnstsw ax
    test al, 0x01
    jz fail
    CHECK80 e_qnan32
    fnclex
    fld qword [snan64]
    fnstsw ax
    test al, 0x01
    jz fail
    CHECK80 e_qnan64
    fnclex

    mov bx, 6
    fninit
    fld1
    fld1
    fld1
    fld1
    fld1
    fld1
    fld1
    fld1
    fld dword [f3]
    fnstsw ax
    and ax, 0x0241
    cmp ax, 0x0241
    jne fail
    CHECK80 e_indef
    fninit

    mov bx, 7
    fld dword [den32]
    fnstsw ax
    test al, 0x02
    jz fail
    CHECK80 e_den32
    fnclex
    fld qword [den64]
    fnstsw ax
    test al, 0x02
    jz fail
    CHECK80 e_den64
    fninit

    mov bx, 8
    fld dword [p1]
    fld dword [p2]
    fld qword [p4]
    fld tword [p8]
    fild dword [p16]
    fadd dword [p32]
    faddp st1, st0
    faddp st1, st0
    faddp st1, st0
    faddp st1, st0
    EXPECT 63

    mov bx, 9
    fld dword [v32]
    fstp dword [w32]
    SAME v32, w32, 4
    fld qword [v64]
    fstp qword [w64]
    SAME v64, w64, 8
    fld tword [v80]
    fstp tword [out80]
    SAME v80, out80, 10
    fild dword [vi32]
    fistp dword [w32]
    SAME vi32, w32, 4

    xor dx, dx
loop10:
    mov bx, dx
    shl bx, 8
    or bx, 10
    fld dword [f4]
    fmul st0, st0               ; 16, the FPU busy for a few cycles
    mov ax, sled10_end
    sub ax, dx
    jmp ax
sled10:
    times 24 nop
sled10_end:
    fadd dword [f6]
    fmul dword [f3]
    fsub dword [f2]
    fdivr dword [f128]
    EXPECT 2
    inc dx
    cmp dx, 24
    jb loop10

    xor dx, dx
loop11:
    mov bx, dx
    shl bx, 8
    or bx, 11
    fld qword [d4]
    mov ax, sled11_end
    sub ax, dx
    jmp ax
sled11:
    times 24 nop
sled11_end:
    fmul dword [f6]             ; 24
    fadd qword [d2]             ; 26
    fiadd dword [i5]            ; 31
    fld tword [p8]              ; 8
    faddp st1, st0              ; 39
    fiadd dword [i20]           ; 59
    fadd qword [d4]             ; 63
    fiadd dword [i45]           ; 108
    EXPECT 108
    inc dx
    cmp dx, 24
    jb loop11

    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

fail:
    mov ax, bx
    mov dx, DATA_PORT
    out dx, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

; the operands of cases 1, 5, 7, 8 and 9: each one crosses a double word (offsets from the
; 16-byte boundary)
align 16
    db 0xEE, 0xEE
v32     dd 1.5                                  ; +2
v64     dq -2.75                                ; +6
    db 0xEE
v80     dq 0xC90FDAA22168C235                   ; +15: 100.53 (pi x 32), as it is
        dw 0x4005
vi32    dd 123456789                            ; +25
p1      dd 1.0                                  ; +29
    db 0xEE, 0xEE
p2      dd 2.0                                  ; +35
p4      dq 4.0                                  ; +39
    db 0xEE, 0xEE
p8      dq 0x8000000000000000                   ; +49: 8.0
        dw 0x4002
p16     dd 16                                   ; +59
p32     dd 32.0                                 ; +63
snan32  dd 0x7F800001                           ; +67
    db 0xEE, 0xEE
snan64  dq 0x7FF0000000000001                   ; +73
den32   dd 0x00000001                           ; +81
    db 0xEE
den64   dq 0x0000000000000001                   ; +86

align 4
; expected images (FSTP m80): mantissa, then sign and exponent
e_a32    dq 0xC000000000000000
         dw 0x3FFF
e_a64    dq 0xB000000000000000
         dw 0xC000
e_ai32   dq 0xEB79A2A000000000
         dw 0x4019
e_qnan32 dq 0xC000010000000000
         dw 0x7FFF
e_qnan64 dq 0xC000000000000800
         dw 0x7FFF
e_indef  dq 0xC000000000000000
         dw 0xFFFF
e_den32  dq 0x8000000000000000
         dw 0x3F6A
e_den64  dq 0x8000000000000000
         dw 0x3BCD

align 4
d2      dq 2.0
d4      dq 4.0
f2      dd 2.0
f3      dd 3.0
f4      dd 4.0
f6      dd 6.0
f16     dd 16.0
f56     dd 56.0
f128    dd 128.0
f2_5    dd 2.5
fm2_5   dd -2.5
i5      dd 5
i20     dd 20
i45     dd 45
i100    dd 100
cw_down dw 0x077F
cw_near dw 0x037F
res     dd 0
w32     dd 0
w64     dq 0
out80   times 10 db 0
