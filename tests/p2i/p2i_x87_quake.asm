; P2i Lab (R14): a loop with the mix of x87 instructions that the Quake demo runs (z486 sim,
; 486DX2-66 setting: FXCH 21 %, FMUL m32 14 %, FLD m32 11 %, FADDP 9.5 %, FLD ST 5.6 %, FILD m32
; 5.3 %, FMUL ST 4.7 %, FISTP m32 4.4 %, FADD m32 4.1 %, FSTP m32 3 %, FNSTSW AX 3 %, FSUB m32),
; a few integer instructions between them, and its time per iteration measured on the cycle
; counter (port FCh) against the Intel486 time.
;
; The 486 time of an iteration (fpu_core.v header; table 10.3, N clocks, C of them concurrent):
; an x87 instruction starts at S = max(tau, E), holds the CPU until S + N - C and ends at
; E = S + N; FNSTSW AX waits for E, then its 3 clocks; an integer instruction adds its clocks.
;
;   instruction         N     C   S (from the iteration's start)   tau after   E after
;   FLD m32             3     0     0                                  3          3
;   FMUL m32           11     8     3                                  6         14
;   FLD m32             3     0    14                                 17         17
;   FMUL m32           11     8    17                                 20         28
;   MOV AX,[SI+12]      1                                             21
;   FLD m32             3     0    28                                 31         31
;   FMUL m32           11     8    31                                 34         42
;   FXCH ST(2)          4     0    42                                 46         46
;   FADDP               10    7    46                                 49         56
;   FADDP               10    7    56                                 59         66
;   FADD m32           10     7    66                                 69         76
;   ADD DX,AX           1                                             70
;   FLD ST(0)           4     0    76                                 80         80
;   FMUL ST,ST(1)      16    13    80                                 83         96
;   FXCH ST(1)          4     0    96                                100        100
;   FSTP m32            7     0   100                                107        107
;   FILD m32         11.5     4   107                              114.5      118.5
;   FMUL m32           11     8 118.5                              121.5      129.5
;   FXCH ST(1)          4     0 129.5                              133.5      133.5
;   FSUB m32           10     7 133.5                              136.5      143.5
;   FCOM ST(1)          4     1 143.5                              146.5      147.5
;   FNSTSW AX           3         (waits for E)                    150.5
;   SAHF                2                                          152.5
;   JAE (taken)         3                                          155.5
;   FXCH ST(1)          4     0 155.5                              159.5      159.5
;   FISTP m32        33.5     0 159.5                                193        193
;   FSTP m32            7     0   193                                200        200
;   INC DX              1                                            201
;   LOOP (taken)        7                                            208
;
; 208 486 clocks per iteration (r14 model486.py). The pacer gives the same: 486DX-33 rate (51401)
; 530.4 cycles, 486DX2-66 rate (102802) 265.2 cycles.
;
; The program: a calibration loop (DEC CX / JNZ, 4 clocks) of 128 and 1152 iterations gives the
; cycles of 4096 486 clocks (K, a whole number: 0.02 % at the 486DX2-66 rate); the x87 loop
; runs 8 iterations, then 16 and 48 between reads of the cycle counter: their difference is the
; time of 32 iterations. Each measured stretch starts on the CPU's 486 schedule (sync: FWAIT
; behind a busy FPU absorbs any credit), so that the credit an instruction leaves (the IN of the
; cycle counter) does not shorten the next stretch. With the pacer on (K above 4600 cycles) the
; iteration must last 208 clocks: from 207.875 to 208.5 (z486 runs it in 224 cycles at Fast,
; faster than both 486 settings). Without the pacer (Fast) only the results are checked.
; (486DX-33 and 486DX2-66 rates: z486 before R14 215.7 and 233.8 clocks, R14 208.0 and 208.0.
; R14 broken on purpose: without the FWAIT / FNSTSW synchronization of the pacer 207.8 and
; 207.2, without its window (acc) 208.0 and 209.0.)
; Port E4: K, the cycles of 32 iterations (two words each), then the three results.
; Status port E0: 01 pass, FF fail (E4 then: 1 result, 2 too fast, 3 too slow).

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CYCLE_PORT  equ 0xFC

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7F0
    fninit

    mov cx, 16                  ; warm-up (the code of cal into the cache)
    call cal
    mov cx, 128
    call cal
    mov [cal1], eax
    mov cx, 1152
    call cal
    sub eax, [cal1]
    mov [kcyc], eax             ; cycles of 4096 486 clocks

    mov cx, 8                   ; warm-up
    call qrun
    mov cx, 16
    call qrun
    mov [q1], eax
    mov cx, 48
    call qrun
    sub eax, [q1]
    mov [qcyc], eax             ; cycles of 32 iterations

    mov dx, DATA_PORT
    mov ax, [kcyc]
    out dx, ax
    mov ax, [kcyc + 2]
    out dx, ax
    mov ax, [qcyc]
    out dx, ax
    mov ax, [qcyc + 2]
    out dx, ax
    mov ax, [out_v + 2]
    out dx, ax
    mov ax, [out_i]
    out dx, ax
    mov ax, [out_d + 2]
    out dx, ax

    ; results: 17.0, 4 (4.5 rounded to even), 279.0
    mov al, 1
    cmp dword [out_v], 0x41880000
    jne fail
    cmp dword [out_i], 4
    jne fail
    cmp dword [out_d], 0x438B8000
    jne fail

    ; time: P = qcyc x 128 / kcyc clocks per iteration (pacer off: kcyc about 4096, the core runs
    ; DEC / JNZ in 4 cycles; 5222 at the 486DX2-66 rate, 10445 at the 486DX-33 rate)
    mov ebx, [kcyc]
    cmp ebx, 4600
    jb pass
    mov eax, [qcyc]
    shl eax, 10                 ; 8 x P x kcyc
    mov [p8k], eax
    mov eax, 1663               ; 8 x 207.875
    mul ebx
    mov ecx, eax
    mov al, 2
    cmp [p8k], ecx
    jb fail
    mov eax, 1668               ; 8 x 208.5
    mul ebx
    mov ecx, eax
    mov al, 3
    cmp [p8k], ecx
    ja fail

pass:
    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

fail:
    mov dx, DATA_PORT
    xor ah, ah
    out dx, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

; sync: the CPU on its 486 schedule: FWAIT waits for the second FSQRT within its duration,
; which absorbs the credit left by the code before (each measured stretch starts the same way)
sync:
    fld1
    fsqrt
    fsqrt
    fstp st0
    fwait
    ret

; cal: CX iterations of DEC CX / JNZ (4 486 clocks each); EAX = cycles
cal:
    call sync
    in eax, CYCLE_PORT
    mov ebp, eax
.l:
    dec cx
    jnz .l
    in eax, CYCLE_PORT
    sub eax, ebp
    ret

; qrun: CX iterations of the loop; EAX = cycles
qrun:
    call sync
    in eax, CYCLE_PORT
    mov ebp, eax
    mov si, vtx
    mov bx, mat
    mov di, out_v
    xor dx, dx
.l:
    fld dword [si]              ; x
    fmul dword [bx]             ; x m0
    fld dword [si + 4]          ; y
    fmul dword [bx + 4]         ; y m1
    mov ax, [si + 12]
    fld dword [si + 8]          ; z
    fmul dword [bx + 8]         ; z m2              st: c b a
    fxch st2                    ;                   st: a b c
    faddp st1, st0
    faddp st1, st0              ; a + b + c
    fadd dword [bx + 12]        ; + t: v = 17
    add dx, ax
    fld st0
    fmul st0, st1               ; v v               st: vv v
    fxch st1
    fstp dword [di]             ; v                 st: vv
    fild dword [si + 12]        ; i = 3
    fmul dword [bx + 16]        ; i scale = 4.5     st: is vv
    fxch st1
    fsub dword [bx + 20]        ; vv - k = 279      st: d is
    fcom st1
    fnstsw ax
    sahf
    jae .ge                     ; 279 >= 4.5: taken
.ge:
    fxch st1                    ;                   st: is d
    fistp dword [di + 4]        ; 4
    fstp dword [di + 8]         ; 279
    inc dx
    loop .l
    in eax, CYCLE_PORT
    sub eax, ebp
    ret

align 4
vtx     dd 1.0, 2.0, 4.0
        dd 3                    ; i
mat     dd 0.5, 0.25, 2.0, 8.0  ; m0 m1 m2 t
        dd 1.5, 10.0            ; scale k
out_v   dd 0
out_i   dd 0
out_d   dd 0
cal1    dd 0
kcyc    dd 0
q1      dd 0
qcyc    dd 0
p8k     dd 0
