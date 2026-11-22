; P2i Lab: FNSTSW AX (the direct status read of the fpu64 x87), 16-bit real-mode code.
;   1  empty stack after FNINIT: 0000h
;   2-4 after compares: C0, no flag, C3, with TOP
;   5  a masked exception flag (ZE)
;   6  right after instructions still in the x87: the status they leave
;   7  an unmasked exception pending: ES and B set, nothing raised (no-wait instruction)
;   8  right after a long instruction (FSQRT): its PE flag
;   then 32 x (FCOM, FNSTSW AX, SAHF, LOOP) for the statistics
; Status port E0: 01 pass, FF fail with AX then the case number in the data port E4.

BITS 16
org 0

start:
    cli
    mov ax, cs
    mov ds, ax
    mov ss, ax
    mov sp, 0x7F0
    fninit
    mov ax, 0xFFFF
    fnstsw ax                   ; empty, TOP 0: 0000
    mov bx, 1
    cmp ax, 0x0000
    jne fail
    fld1                        ; TOP 7
    fldz                        ; TOP 6: ST0 = 0, ST1 = 1
    fcom st1                    ; 0 < 1: C0
    fnstsw ax
    mov bx, 2
    cmp ax, 0x3100              ; TOP 6, C0
    jne fail
    fxch st1
    fcom st1                    ; 1 > 0: no flag
    fnstsw ax
    mov bx, 3
    cmp ax, 0x3000
    jne fail
    fcom st0                    ; equal: C3
    fnstsw ax
    mov bx, 4
    cmp ax, 0x7000
    jne fail
    fdiv st0, st1               ; 1 / 0: ZE (masked), infinity
    fnstsw ax
    mov bx, 5
    and ax, 0x3804
    cmp ax, 0x3004
    jne fail
    fnclex
    ; 6: right after instructions the x87 has not finished
    fld1
    fld1
    fdivp st1                   ; 1 / 1
    fld1
    fcompp                      ; 1 == 1: C3, two pops
    fnstsw ax
    mov bx, 6
    cmp ax, 0x7000
    jne fail
    ; 7: zero divide unmasked: the exception stays pending, FNSTSW AX reports it
    fninit
    fldcw [cw_ze]
    fld1
    fldz
    fdivp st1                   ; 1 / 0: stopped, ES and B
    fnstsw ax
    mov bx, 7
    and ax, 0xB884
    cmp ax, 0xB084              ; B, TOP 6, ES, ZE
    jne fail
    fnclex
    fninit
    ; 8: the precision flag of a long instruction
    fldpi
    fsqrt
    fnstsw ax
    mov bx, 8
    and ax, 0x3820
    cmp ax, 0x3820              ; TOP 7, PE
    jne fail
    fninit
    fld1
    fldz
    mov cx, 32
l:  fcom st1
    fnstsw ax
    sahf
    loop l
    mov al, 1
    out 0xE0, al
    hlt
    jmp $
fail:
    mov dx, 0xE4
    out dx, ax
    mov ax, bx
    out dx, ax
    mov al, 0xFF
    out 0xE0, al
    hlt
    jmp $

align 2
cw_ze dw 0x037B
