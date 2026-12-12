; p2i_mswap.asm - P2i Lab (2026-12-12): the check of R27 (mswap, the Fast core's FPU multiplier takes as its multiplier the
; operand whose significand has more low zero 16-bit chunks). Products of 29 extended values of every chunk shape (the lowest
; set bit in each 16-bit chunk, 24-, 27-, 28-, 53- and 64-bit significands, the PC 24 tie 1 + 2^-12 squared), signs, exponents
; near overflow and underflow, a denormal, zero, infinity and a NaN: FMUL ST(0), ST(1) and FMULP ST(1), ST(0) on every pair,
; FMUL m64 (12 doubles), FMUL m32 (12 floats) and FIMUL m32 (8 integers) on every value, each under the 12 control words
; (PC 24 / 53 / 64 x the four rounding modes, every exception masked). Per pair and form (port E4): a 32-bit hash (two words)
; of the 12 results stored as m80 with their status words (flags, C1). The words are compared between versions: src-b6
; (before R27), R27, +p2i_mswap_off; +p2i_mswap_break (the swap's multiplier chunks after the first read from the old Y)
; must change them. Status E0: 01 at the end.

BITS 16
org 0

STATUS_PORT equ 0xE0
OUT_PORT    equ 0xE4
NV          equ 29
ND          equ 12
NF          equ 12
NI          equ 8
NCW         equ 12

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0xFFF0
    fninit
    xor ebp, ebp                    ; the hash of every pair
    mov ax, 0x5A27
    out OUT_PORT, ax

    ; FMUL ST(0), ST(1) (form 0) and FMULP ST(1), ST(0) (form 1): every pair of values
    mov word [vi], 0
reg_i:
    mov word [vj], 0
reg_j:
    mov word [form], 0
    call run_cws
    mov word [form], 1
    call run_cws
    inc word [vj]
    cmp word [vj], NV
    jb reg_j
    inc word [vi]
    cmp word [vi], NV
    jb reg_i

    ; FMUL m64 (form 2), FMUL m32 (form 3), FIMUL m32 (form 4): every value with every memory operand
    mov word [form], 2
    mov word [nj], ND
    call mem_loop
    mov word [form], 3
    mov word [nj], NF
    call mem_loop
    mov word [form], 4
    mov word [nj], NI
    call mem_loop

    mov ax, 0x5A28
    out OUT_PORT, ax
    mov ax, bp
    out OUT_PORT, ax
    shr ebp, 16
    mov ax, bp
    out OUT_PORT, ax
    mov al, 0x01
    mov dx, STATUS_PORT
    out dx, al
    hlt
    jmp $

mem_loop:
    mov word [vi], 0
.mi:
    mov word [vj], 0
.mj:
    call run_cws
    inc word [vj]
    mov ax, [vj]
    cmp ax, [nj]
    jb .mj
    inc word [vi]
    cmp word [vi], NV
    jb .mi
    ret

; run_cws: the form [form] on values [vi] (and [vj]) under the 12 control words; the hash of the 12 results to port E4 (the
; operands' offsets computed once; FNCLEX between cases, the stack emptied by the case itself)
run_cws:
    xor ebx, ebx
    mov ax, [vi]
    mov dx, 10
    mul dx
    mov [pa], ax                    ; vals + pa: value vi
    mov ax, [vj]
    mov cx, [form]
    cmp cx, 2
    jae .pm
    mov dx, 10
    mul dx                          ; vals + pb: value vj
    jmp .pset
.pm:
    shl ax, 2                       ; flts / ints + pb
    cmp cx, 2
    jne .pset
    shl ax, 1                       ; dbls + pb
.pset:
    mov [pb], ax
    mov word [cwk], 0
.lp:
    fnclex
    mov si, [cwk]
    shl si, 1
    fldcw [cws + si]
    mov si, [pa]
    mov di, [pb]
    mov cx, [form]
    cmp cx, 2
    jae .mem
    fld tword [vals + di]           ; ST(0) = b
    fld tword [vals + si]           ; ST(0) = a, ST(1) = b
    cmp cx, 1
    je .f1
    fmul st0, st1                   ; D8 C9
    fstp tword [rbuf]
    fnstsw word [rbuf + 10]
    fstp st0                        ; b
    jmp .h
.f1:
    fmulp st1, st0                  ; DE C9: ST(1) = b x a, popped
    jmp .done
.mem:
    fld tword [vals + si]
    cmp cx, 3
    je .f3
    ja .f4
    fmul qword [dbls + di]
    jmp .done
.f3:
    fmul dword [flts + di]
    jmp .done
.f4:
    fimul dword [ints + di]
.done:
    fstp tword [rbuf]
    fnstsw word [rbuf + 10]
.h:
    rol ebx, 5
    add ebx, [rbuf]
    rol ebx, 5
    add ebx, [rbuf + 4]
    rol ebx, 5
    add ebx, [rbuf + 8]
    inc word [cwk]
    cmp word [cwk], NCW
    jb .lp
    mov ax, bx
    out OUT_PORT, ax
    mov eax, ebx
    shr eax, 16
    out OUT_PORT, ax
    rol ebp, 5
    add ebp, ebx
    ret

align 8
; the control words: PC 24, 53, 64 x RC nearest, down, up, chop; every exception masked
cws:    dw 0x007F, 0x047F, 0x087F, 0x0C7F, 0x027F, 0x067F, 0x0A7F, 0x0E7F, 0x037F, 0x077F, 0x0B7F, 0x0F7F

; the extended values: significand, sign and exponent (the lowest set bit and the multiplier's first chunk k0 in comments)
vals:
    dq 0x8000000000000000
    dw 0x3FFF                       ;  0: 1.0 (bit 63, k0 3)
    dq 0xC000000000000000
    dw 0x3FFF                       ;  1: 1.5 (bit 62, k0 3)
    dq 0xC90FDB0000000000
    dw 0x4000                       ;  2: pi as a float (24 bits: bit 40, k0 2)
    dq 0xC90FDAA22168C000
    dw 0x4000                       ;  3: pi as a double (53 bits: bit 14, k0 0)
    dq 0xC90FDAA22168C235
    dw 0x4000                       ;  4: pi (64 bits: bit 0, k0 0)
    dq 0xFFFFFFFF00000000
    dw 0x401E                       ;  5: bit 32, k0 2
    dq 0x8000000080000000
    dw 0x3FFE                       ;  6: bit 31, k0 1
    dq 0x8000000000010000
    dw 0x3FFF                       ;  7: bit 16, k0 1
    dq 0x8000800000000000
    dw 0x3FFF                       ;  8: bit 47, k0 2
    dq 0x8001000000000000
    dw 0xBFFF                       ;  9: negative, bit 48, k0 3
    dq 0xFFFFFFFFFFFFFFFF
    dw 0x3FFF                       ; 10: 64 ones
    dq 0xFFFFFFE000000000
    dw 0x3FFF                       ; 11: 27 ones (S_M27 with another short one)
    dq 0xFFFFFFF000000000
    dw 0x3FFF                       ; 12: 28 ones (bit 36, k0 2)
    dq 0x8000000000000001
    dw 0x0001                       ; 13: the smallest exponent (underflows)
    dq 0xF000000000000000
    dw 0x7FFE                       ; 14: the largest exponent (overflows)
    dq 0xE000000000000000
    dw 0xBFFF                       ; 15: -1.75
    dq 0x0000000000001234
    dw 0x0000                       ; 16: a denormal (S_NORMA / S_NORMB)
    dq 0x0000000000000000
    dw 0x0000                       ; 17: zero
    dq 0x8000000000000000
    dw 0x7FFF                       ; 18: infinity
    dq 0xC000000000000001
    dw 0x7FFF                       ; 19: a quiet NaN
    dq 0xA5A5A5A5A5A5A5A5
    dw 0x3FFE                       ; 20: bit 0
    dq 0x9E3779B97F4A0000
    dw 0x3FFF                       ; 21: bit 17, k0 1
    dq 0x8000000000000000
    dw 0x3FBF                       ; 22: 2^-64
    dq 0x8008000000000000
    dw 0x3FFF                       ; 23: 1 + 2^-12 (its square is a PC 24 tie)
    dq 0x8000000100000000
    dw 0x3FFF                       ; 24: 1 + 2^-31 (bit 32, k0 2)
    dq 0xFFFFFF0000000000
    dw 0x3FFE                       ; 25: 24 ones (S_M27 with another short one)
    dq 0xD555555555555555
    dw 0x3FFD                       ; 26: bit 0
    dq 0x8000000000000800
    dw 0x3FFF                       ; 27: 1 + 2^-52 (bit 11, k0 0)
    dq 0xB504F333F9DE6400
    dw 0x3FFF                       ; 28: sqrt(2) as a double (bit 10, k0 0)

align 8
dbls:   dq 1.0, 3.141592653589793, 0.1, 0.3333333333333333, -2.5, 1.0e300, 1.0e-300, 0.75, 1.0000000000000002
        dq 123456789.0, 1.4142135623730951, 6.02214076e23
flts:   dd 1.0, 3.14159265, 0.1, 0.33333334, -2.5, 3.4e38, 1.2e-38, 0.75, 1.00000012, 16777215.0, 1.41421356, 1.0e10
ints:   dd 1, -1, 3, 1000000, 0x7FFFFFFF, 0x80000000, 65536, 12345

vi:     dw 0
vj:     dw 0
nj:     dw 0
form:   dw 0
cwk:    dw 0
pa:     dw 0
pb:     dw 0
align 8
rbuf:    times 12 db 0
