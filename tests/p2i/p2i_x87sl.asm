; P2i Lab (x87sl, the Fast core): the instruction after an x87 one issues in that one's last word instead of the RNI delay slot behind
; it (hardwired_control.sv x87sl_slot): behind a one-word register overlay (B30: FXCH, FADDP, FMUL, FSTP / FLD ST(i), FDIV ...
; ST(i)) in the cycle in which the bridge takes its command, behind a direct m32 load or arithmetic form (9C5) in the one in which
; its operand goes to x87_control. Every value is exact.
;   A (19 cases x 2 FPU states x 3 alignments, every exception masked) the register form followed at once by an x87 memory form
;     (FLD m32, FMUL m32, FIADD m16, FLD m64, FSTP / FST m32, FSTP m64, FLDCW, FNSTSW m16), an integer instruction (ADD, a load, a
;     store, a push, JZ taken and not taken), two register forms with a NOP between, and the controls the rule leaves out (FNSTSW
;     AX, FLD ST(0), FWAIT). Behind an FDIV (the FPU busy: the command waits in the bridge) and with the FPU idle; 0 to 2 NOPs
;     before the register form.
;   B (2 cases x 3) CR0.TS set: the register form falls back to the 80386 routine at its issue and raises #NM (vector 7) there; the
;     handler clears TS and returns to it; then the next one runs.
;   C (5 cases x 3) CR0.NE set, #MF (vector 16). C1: an unmasked ZE pending before FXCH ST(1): it falls back and faults before it
;     runs. C2-C5: FDIV ST,ST(1) by zero with ZE unmasked goes direct and raises ZE at its end (ST(0) left as it was), then FLD
;     ST(0) (C2), FADD m32 (C3), FXCH ST(1) (C5): #MF at that instruction, which runs after the handler; INC BX (C4): no fault
;     there, #MF at the FWAIT after it.
;   D (1 case x 2 FPU states x 3) the x87 pointers of FXCH ST(1) whose successor (ADD BX,3) takes its slot are the FXCH's: FNSTENV's
;     FIP minus the FXCH's offset is that of a reference FXCH ST(1) followed by FWAIT (never in the slot), the FOP is 01C9 in both.
;   E (20 cases x 2 FPU states x 3) an m32 form followed at once by the same kinds: ADD, ADC (CF from before), a load, a load through
;     a register written just before, a store, a push, JZ taken and not taken, XCHG (microcode), FXCH, FADDP, FLD m32, FSTP m32,
;     FNSTSW AX, FLDCW, FWAIT, and an operand across two double words; E18: the pointers of an FLD m32 (FIP, FOP, FDP);
;     E19, E20: FXCH or FLD m32, then an LEA with a three-term address, ready a cycle late.
;   F (3 cases x 3) FDIV m32 by zero with ZE unmasked, then FXCH ST(1) (F1), FLD m32 (F2): #MF at that instruction, which then runs;
;     INC BX (F3): #MF at the FWAIT after it.
; A trap record is the trap count (low word) and the first saved IP minus the expected instruction's (high word): 00000001 when right.
; Broken versions it must catch (simulation): +p2i_x87sl_break=1 (a register form takes a register form's slot: C2 and C5), =2 (the
; slot without the test that the instruction is over), =3 (an m32 form's slot under unmasked exceptions too: F1). With +p2i_x87sl_off it passes with no slot taken ("x87sl coverage").
; Status port E0: 01 pass, FF fail (port E4 then: the index of the first wrong double word, its value, low word first, then the
; expected value; DEAD: more than three traps in a case).

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

    jmp near start
times 0x100 - ($ - $$) db 0         ; the interrupt vectors, if this code sits at 0

%macro PAD 1
  %rep %1
    nop
  %endrep
%endmacro

; ST = 1 2 7, behind an FDIV (%1 = 1: the FPU busy) or at once (%1 = 0)
%macro SETUP 1
    fninit
    fld dword [c7]
    fld dword [c2]
    fld dword [c3]              ; 3 2 7
  %if %1
    fdiv st0, st0               ; 1 2 7 (the FPU busy)
  %else
    fstp st0
    fld1                        ; 1 2 7
  %endif
%endmacro

%macro CLR 0
    mov word [fcnt], 0
    mov word [fip], 0
%endmacro

%macro TSON 0
    smsw ax
    or al, 8
    lmsw ax
%endmacro

; the trap count (low word) and the first saved IP minus %1 (high word: 0 when right)
%macro TRAPREC 1
    mov ax, [fcnt]
    mov [di], ax
    mov ax, [fip]
    sub ax, %1
    mov [di + 2], ax
    add di, 4
%endmacro

; TOP (status word bits 13:11)
%macro TOPREC 0
    fnstsw ax
    and ax, 0x3800
    mov [di], ax
    mov word [di + 2], 0
    add di, 4
%endmacro

; BX as a double word at [di + %1]
%macro BXREC 1
    mov [di + %1], bx
    mov word [di + %1 + 2], 0
%endmacro

; ------------------------------------------------------------------ A (%1: NOPs before, %2: FPU busy)
; A1: FXCH ST(2), FLD m32                                       -> 4 7 2 1
%macro A1 2
    SETUP %2
    PAD %1
    fxch st2                    ; 7 2 1
    fld dword [c4]              ; 4 7 2 1
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    fstp dword [di + 12]
    add di, 16
%endmacro

; A2: FXCH ST(1), FMUL m32                                      -> 6 1 7
%macro A2 2
    SETUP %2
    PAD %1
    fxch st1                    ; 2 1 7
    fmul dword [c3]             ; 6 1 7
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    add di, 12
%endmacro

; A3: FADDP ST(2),ST, FSTP m32                                  -> 2 8
%macro A3 2
    SETUP %2
    PAD %1
    faddp st2, st0              ; 2 8
    fstp dword [di]             ; 8
    fstp dword [di + 4]
    add di, 8
%endmacro

; A4: FMUL ST,ST(1), FST m32                                    -> 2, then 2 2 7
%macro A4 2
    SETUP %2
    PAD %1
    fmul st0, st1               ; 2 2 7
    fst dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    fstp dword [di + 12]
    add di, 16
%endmacro

; A5: FSTP ST(1), ADD BX,3                                      -> 1 7, BX 8
%macro A5 2
    mov bx, 5
    SETUP %2
    PAD %1
    fstp st1                    ; 1 7
    add bx, 3
    fstp dword [di]
    fstp dword [di + 4]
    BXREC 8
    add di, 12
%endmacro

; A6: FLD ST(2), MOV BX,m16 (a load)                            -> 7 1 2 7, BX 5
%macro A6 2
    SETUP %2
    PAD %1
    fld st2                     ; 7 1 2 7
    mov bx, [w5]
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    fstp dword [di + 12]
    BXREC 16
    add di, 20
%endmacro

; A7: FXCH ST(2), FLDCW m16 (037F: the control word it has)     -> 037F, 7 2 1
%macro A7 2
    SETUP %2
    PAD %1
    fxch st2                    ; 7 2 1
    fldcw word [cw37f]
    fnstcw word [di]
    mov word [di + 2], 0
    fstp dword [di + 4]
    fstp dword [di + 8]
    fstp dword [di + 12]
    add di, 16
%endmacro

; A8: FADDP ST(1),ST, FNSTSW m16                                -> TOP 6, 3 7
%macro A8 2
    SETUP %2
    PAD %1
    faddp st1, st0              ; 3 7
    fnstsw word [di]
    and word [di], 0x3800
    mov word [di + 2], 0
    fstp dword [di + 4]
    fstp dword [di + 8]
    add di, 12
%endmacro

; A9: FXCH ST(1), JZ taken                                      -> 2 1 7, BX 1
%macro A9 2
    xor bx, bx                  ; ZF = 1 (the x87 instructions leave EFLAGS alone)
    SETUP %2
    PAD %1
    fxch st1                    ; 2 1 7
    jz %%t
    mov bx, 0x0BAD
%%t:
    inc bx
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    BXREC 12
    add di, 16
%endmacro

; A10: FXCH ST(2), JZ not taken                                 -> 7 2 1, BX 6
%macro A10 2
    mov bx, 2
    cmp bx, 3                   ; ZF = 0
    SETUP %2
    PAD %1
    fxch st2                    ; 7 2 1
    jz %%t
    add bx, 4
%%t:
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    BXREC 12
    add di, 16
%endmacro

; A11: FXCH ST(1), FNSTSW AX (a register form: not in the slot) -> TOP 5, 2 1 7
%macro A11 2
    SETUP %2
    PAD %1
    fxch st1                    ; 2 1 7
    fnstsw ax
    and ax, 0x3800
    mov [di], ax
    mov word [di + 2], 0
    fstp dword [di + 4]
    fstp dword [di + 8]
    fstp dword [di + 12]
    add di, 16
%endmacro

; A12: FXCH ST(1), FLD ST(0) (a register form: not in the slot) -> 2 2 1 7
%macro A12 2
    SETUP %2
    PAD %1
    fxch st1                    ; 2 1 7
    fld st0                     ; 2 2 1 7
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    fstp dword [di + 12]
    add di, 16
%endmacro

; A13: FXCH ST(1), FWAIT (no slot successor)                    -> 2 1 7
%macro A13 2
    SETUP %2
    PAD %1
    fxch st1                    ; 2 1 7
    fwait
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    add di, 12
%endmacro

; A14: FXCH ST(1), FIADD m16                                    -> 5 1 7
%macro A14 2
    SETUP %2
    PAD %1
    fxch st1                    ; 2 1 7
    fiadd word [w3]             ; 5 1 7
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    add di, 12
%endmacro

; A15: FXCH ST(1), FLD m64                                      -> 5 2 1 7
%macro A15 2
    SETUP %2
    PAD %1
    fxch st1                    ; 2 1 7
    fld qword [q5]              ; 5 2 1 7
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    fstp dword [di + 12]
    add di, 16
%endmacro

; A16: FADDP ST(1),ST, FSTP m64                                 -> 3.0 (m64), 7
%macro A16 2
    SETUP %2
    PAD %1
    faddp st1, st0              ; 3 7
    fstp qword [di]             ; 7
    fstp dword [di + 8]
    add di, 12
%endmacro

; A17: FXCH ST(2), MOV m16,BX (a store)                         -> 1234, 7 2 1
%macro A17 2
    mov bx, 0x1234
    SETUP %2
    PAD %1
    fxch st2                    ; 7 2 1
    mov [di], bx
    mov word [di + 2], 0
    fstp dword [di + 4]
    fstp dword [di + 8]
    fstp dword [di + 12]
    add di, 16
%endmacro

; A18: FXCH ST(1), PUSH BX                                      -> 4321, 2 1 7
%macro A18 2
    mov bx, 0x4321
    SETUP %2
    PAD %1
    fxch st1                    ; 2 1 7
    push bx
    pop cx
    mov [di], cx
    mov word [di + 2], 0
    fstp dword [di + 4]
    fstp dword [di + 8]
    fstp dword [di + 12]
    add di, 16
%endmacro

; A19: FXCH ST(1), NOP, FXCH ST(2), FLD m32 (behind the FDIV the second FXCH's command waits in
; the bridge behind the first one's)                            -> 4 7 1 2
%macro A19 2
    SETUP %2
    PAD %1
    fxch st1                    ; 2 1 7
    nop
    fxch st2                    ; 7 1 2
    fld dword [c4]              ; 4 7 1 2
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    fstp dword [di + 12]
    add di, 16
%endmacro

; ------------------------------------------------------------------ B (%1: NOPs before)
; B1: CR0.TS: FXCH ST(1) (#NM, then it runs), ADD BX,3          -> trap 1 at it, 2 1 7, BX 8
%macro B1 1
    SETUP 0                     ; 1 2 7
    CLR
    mov bx, 5
    TSON
    PAD %1
%%p:
    fxch st1                    ; #NM here (a 486), then 2 1 7
    add bx, 3
    TRAPREC %%p
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    BXREC 12
    add di, 16
%endmacro

; B2: CR0.TS: FADDP ST(1),ST (#NM, then it runs), FLD m32       -> trap 1 at it, 4 3 7
%macro B2 1
    SETUP 0                     ; 1 2 7
    CLR
    TSON
    PAD %1
%%p:
    faddp st1, st0              ; #NM here, then 3 7
    fld dword [c4]              ; 4 3 7
    TRAPREC %%p
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    add di, 12
%endmacro

; ------------------------------------------------------------------ C (%1: NOPs before; CR0.NE set)
; C1: ZE unmasked and pending: FXCH ST(1) faults (#MF) before it runs, then runs; ADD BX,3
;                                                               -> trap 1 at it, TOP 5, +inf 2 0, BX 8
%macro C1 1
    fninit
    fldz
    fld1
    fdiv st0, st1               ; +inf 0, ZE set (masked)
    fld dword [c2]              ; 2 +inf 0
    CLR
    fldcw word [unmask_ze]      ; ZE unmasked: pending
    fnstsw ax                   ; (a no-wait form) the FPU idle
    mov bx, 5
    PAD %1
%%p:
    fxch st1                    ; #MF here (a 486), then +inf 2 0
    add bx, 3
    fwait
    TRAPREC %%p
    TOPREC
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    BXREC 12
    add di, 16
%endmacro

; ST = 1 0 with ZE unmasked, the FPU idle; FDIV ST,ST(1) after it raises ZE at its end (ST(0) stays 1)
%macro DIVZ 0
    fninit
    fldcw word [unmask_ze]
    fldz
    fld1                        ; 1 0
    CLR
    fnstsw ax                   ; the FPU idle
    mov bx, 5
%endmacro

; C2: FDIV by zero, FLD ST(0): #MF at it, then it runs          -> trap 1 at it, TOP 5, 1 1 0
%macro C2 1
    DIVZ
    PAD %1
    fdiv st0, st1               ; ZE (unmasked) at its end
%%s:
    fld st0                     ; #MF here (a 486), then 1 1 0
    fwait
    TRAPREC %%s
    TOPREC
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    add di, 12
%endmacro

; C3: FDIV by zero, FADD m32: #MF at it, then it runs           -> trap 1 at it, TOP 6, 3 0
%macro C3 1
    DIVZ
    PAD %1
    fdiv st0, st1
%%s:
    fadd dword [c2]             ; #MF here, then 3 0
    fwait
    TRAPREC %%s
    TOPREC
    fstp dword [di]
    fstp dword [di + 4]
    add di, 8
%endmacro

; C4: FDIV by zero, INC BX (no fault), FWAIT: #MF at the FWAIT  -> trap 1 at the FWAIT, TOP 6, 1 0, BX 6
%macro C4 1
    DIVZ
    PAD %1
    fdiv st0, st1
    inc bx
%%w:
    fwait                       ; #MF here
    TRAPREC %%w
    TOPREC
    fstp dword [di]
    fstp dword [di + 4]
    BXREC 8
    add di, 12
%endmacro

; C5: FDIV by zero, FXCH ST(1): #MF at it, then it runs         -> trap 1 at it, TOP 6, 0 1
%macro C5 1
    DIVZ
    PAD %1
    fdiv st0, st1
%%s:
    fxch st1                    ; #MF here, then 0 1
    fwait
    TRAPREC %%s
    TOPREC
    fstp dword [di]
    fstp dword [di + 4]
    add di, 8
%endmacro

; ------------------------------------------------------------------ D (%1: NOPs before, %2: FPU busy)
; D1: FNSTENV (16-bit real-mode image: offset 6 FIP bits 15:0, offset 8 bits 10:0 FOP) after a
; reference FXCH ST(1); FWAIT, then after FXCH ST(1); ADD BX,3
;                         -> (FIP delta 0, FOP 01C9), (reference FOP 01C9, BX 8)
%macro D1 2
    SETUP %2
    PAD %1
%%r:
    fxch st1                    ; the reference (FWAIT never takes the slot)
    fwait
    fnstenv [env]
    mov ax, [env + 6]
    sub ax, %%r
    mov [dref], ax              ; its FIP minus its offset
    mov ax, [env + 8]
    and ax, 0x07FF
    mov [di + 4], ax            ; its FOP
    mov bx, 5
    SETUP %2
    PAD %1
%%p:
    fxch st1                    ; the case
    add bx, 3
    fnstenv [env]
    mov ax, [env + 6]
    sub ax, %%p
    sub ax, [dref]
    mov [di], ax                ; 0: the FXCH's FIP, not the ADD's
    mov ax, [env + 8]
    and ax, 0x07FF
    mov [di + 2], ax            ; the FXCH's FOP
    mov [di + 6], bx
    add di, 8
%endmacro

; BX and AX, CX and DX to memory
%macro KEPT 0
    mov [di], bx
    mov [di + 2], ax
    mov [di + 4], cx
    mov [di + 6], dx
    add di, 8
%endmacro
; the stack to memory, top first
%macro STO3 0
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    add di, 12
%endmacro
%macro STO4 0
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    fstp dword [di + 12]
    add di, 16
%endmacro

; ------------------------------------------------------------------ E (%1: NOPs before, %2: FPU busy): ST = 1 2 7, then an m32 form
; E1: FLD m32, ADD BX,3                                         -> 4 1 2 7, BX 8
%macro E1 2
    mov bx, 5
    SETUP %2
    PAD %1
    fld dword [c4]
    add bx, 3
    STO4
    BXREC 0
    add di, 4
%endmacro
; E2: CF set, FMUL m32, ADC BX,0                                -> 3 2 7, BX 6
%macro E2 2
    mov bx, 5
    SETUP %2
    PAD %1
    stc
    fmul dword [c3]
    adc bx, 0
    STO3
    BXREC 0
    add di, 4
%endmacro
; E3: FADD m32, MOV BX,m16                                      -> 5 2 7, BX 5
%macro E3 2
    xor bx, bx
    SETUP %2
    PAD %1
    fadd dword [c4]
    mov bx, [w5]
    STO3
    BXREC 0
    add di, 4
%endmacro
; E4: ADD SI,4 then FLD [SI], MOV BX,[SI+4]                     -> 3 1 2 7, BX 4.0's high word
%macro E4 2
    mov si, c2
    SETUP %2
    PAD %1
    add si, c3 - c2
    fld dword [si]
    mov bx, [si + 4 + 2]
    STO4
    BXREC 0
    add di, 4
%endmacro
; E5: FSUB m32, MOV m16,BX                                      -> 1234, -2 2 7
%macro E5 2
    mov bx, 0x1234
    mov dword [di], 0
    SETUP %2
    PAD %1
    fsub dword [c3]
    mov [di], bx
    add di, 4
    STO3
%endmacro
; E6: FILD m32, PUSH BX                                         -> 4321, 9 1 2 7
%macro E6 2
    mov bx, 0x4321
    SETUP %2
    PAD %1
    fild dword [i9]
    push bx
    pop cx
    mov [di], cx
    mov word [di + 2], 0
    add di, 4
    STO4
%endmacro
; E7: ZF set, FLD m32, JZ taken                                 -> 4 1 2 7, BX 1
%macro E7 2
    SETUP %2
    PAD %1
    xor bx, bx
    fld dword [c4]
    jz %%t
    mov bx, 0x0BAD
%%t:
    inc bx
    STO4
    BXREC 0
    add di, 4
%endmacro
; E8: ZF clear, FLD m32, JZ not taken                           -> 4 1 2 7, BX 6
%macro E8 2
    mov bx, 2
    SETUP %2
    PAD %1
    cmp bx, 3
    fld dword [c4]
    jz %%t
    add bx, 4
%%t:
    STO4
    BXREC 0
    add di, 4
%endmacro
; E9: FIMUL m32, XCHG BX,CX                                     -> 9 2 7, BX 7
%macro E9 2
    mov bx, 5
    mov cx, 7
    SETUP %2
    PAD %1
    fimul dword [i9]
    xchg bx, cx
    STO3
    BXREC 0
    add di, 4
%endmacro
; E10: FLD m32, FXCH ST(2)                                      -> 2 1 4 7
%macro E10 2
    SETUP %2
    PAD %1
    fld dword [c4]
    fxch st2
    STO4
%endmacro
; E11: FMUL m32, FADDP ST(1),ST                                 -> 5 7
%macro E11 2
    SETUP %2
    PAD %1
    fmul dword [c3]
    faddp st1, st0
    fstp dword [di]
    fstp dword [di + 4]
    add di, 8
%endmacro
; E12: FLD m32, FLD m32, FMUL m32                               -> 12 4 1 2 (7)
%macro E12 2
    SETUP %2
    PAD %1
    fld dword [c4]
    fld dword [c3]
    fmul dword [c4]
    STO4
    fstp st0
%endmacro
; E13: FLD m32, FSTP m32                                        -> 4, 1 2 7
%macro E13 2
    SETUP %2
    PAD %1
    fld dword [c4]
    fstp dword [di]
    add di, 4
    STO3
%endmacro
; E14: FLD m32, FNSTSW AX                                       -> TOP 4, 4 1 2 7
%macro E14 2
    SETUP %2
    PAD %1
    fld dword [c4]
    fnstsw ax
    and ax, 0x3800
    mov [di], ax
    mov word [di + 2], 0
    add di, 4
    STO4
%endmacro
; E15: FLD m32, FLDCW m16 (to single precision: 027F is double, 007F single), FADD m32, the word back -> 007F, 8 1 2 7
%macro E15 2
    SETUP %2
    PAD %1
    fld dword [c4]
    fldcw word [cw07f]
    fadd dword [c4]
    fnstcw word [di]
    mov word [di + 2], 0
    fldcw word [cw37f]
    add di, 4
    STO4
%endmacro
; E16: FLD m32, FWAIT, ADD BX,3                                 -> 4 1 2 7, BX 8
%macro E16 2
    mov bx, 5
    SETUP %2
    PAD %1
    fld dword [c4]
    fwait
    add bx, 3
    STO4
    BXREC 0
    add di, 4
%endmacro
; E17: FLD m32 across two double words, FLD m32, ADD BX,3       -> 4 5.5 1 2 (7), BX 8
%macro E17 2
    mov bx, 5
    SETUP %2
    PAD %1
    fld dword [c55 + 2]
    fld dword [c4]
    add bx, 3
    STO4
    fstp st0
    BXREC 0
    add di, 4
%endmacro
; E18: FLD m32, ADD BX,3, FNSTENV                               -> FIP delta 0 and FOP 0106, FDP delta 0 and BX 8
%macro E18 2
    SETUP %2
%%r:
    fld dword [c4]              ; the reference (FWAIT never takes the slot)
    fwait
    fnstenv [env]
    mov ax, [env + 6]
    sub ax, %%r
    mov [dref], ax
    fldcw word [cw37f]
    mov bx, 5
    SETUP %2
    PAD %1
%%p:
    fld dword [c4]
    add bx, 3
    fnstenv [env]
    fldcw word [cw37f]
    mov ax, [env + 6]
    sub ax, %%p
    sub ax, [dref]
    mov [di], ax
    mov ax, [env + 8]
    and ax, 0x07FF
    mov [di + 2], ax
    mov ax, [env + 10]
    sub ax, c4
    mov [di + 4], ax
    mov [di + 6], bx
    add di, 8
%endmacro

; E19: FXCH ST(1), LEA BX,[BX+SI+3] (a three-term address waits a cycle more in D2: it misses the slot and takes the
; RNI delay slot)                                              -> 2 1 7, BX 17, AX CX DX kept
%macro E19 2
    SETUP %2
    mov bx, 5
    mov si, 9
    mov ax, 0x1111
    mov cx, 0x2222
    mov dx, 0x3333
    PAD %1
    fxch st1
    lea bx, [bx + si + 3]
    KEPT
    STO3
%endmacro
; E20: FLD m32, LEA BX,[BX+SI+3]                                -> 4 1 2 7, BX 17, AX CX DX kept
%macro E20 2
    SETUP %2
    mov bx, 5
    mov si, 9
    mov ax, 0x1111
    mov cx, 0x2222
    mov dx, 0x3333
    PAD %1
    fld dword [c4]
    lea bx, [bx + si + 3]
    KEPT
    STO4
%endmacro

; ------------------------------------------------------------------ F (%1: NOPs before; CR0.NE set): ST = 1 0, ZE unmasked, FDIV m32 by 0
; F1: FXCH ST(1): #MF at it, then it runs                       -> trap 1 at it, TOP 6, 0 1
%macro F1 1
    DIVZ
    PAD %1
    fdiv dword [c0]
%%s:
    fxch st1
    fwait
    TRAPREC %%s
    TOPREC
    fstp dword [di]
    fstp dword [di + 4]
    add di, 8
%endmacro
; F2: FLD m32: #MF at it, then it runs                          -> trap 1 at it, TOP 5, 4 1 0
%macro F2 1
    DIVZ
    PAD %1
    fdiv dword [c0]
%%s:
    fld dword [c4]
    fwait
    TRAPREC %%s
    TOPREC
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    add di, 12
%endmacro
; F3: INC BX (no fault), FWAIT: #MF at the FWAIT                -> trap 1 at the FWAIT, TOP 6, 1 0, BX 6
%macro F3 1
    DIVZ
    PAD %1
    fdiv dword [c0]
    inc bx
%%w:
    fwait
    TRAPREC %%w
    TOPREC
    fstp dword [di]
    fstp dword [di + 4]
    BXREC 8
    add di, 12
%endmacro


start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0xFFF0
    xor ax, ax
    mov fs, ax
    mov word [fs:7*4], trap7
    mov [fs:7*4 + 2], cs
    mov word [fs:16*4], trap16
    mov [fs:16*4 + 2], cs
    mov eax, cr0
    or eax, 0x20                ; NE: an x87 error raises #MF (vector 16)
    mov cr0, eax
    mov di, res

%assign BUSY 1
%rep 2
  %assign K 0
  %rep 3
    A1 K, BUSY
    A2 K, BUSY
    A3 K, BUSY
    A4 K, BUSY
    A5 K, BUSY
    A6 K, BUSY
    A7 K, BUSY
    A8 K, BUSY
    A9 K, BUSY
    A10 K, BUSY
    A11 K, BUSY
    A12 K, BUSY
    A13 K, BUSY
    A14 K, BUSY
    A15 K, BUSY
    A16 K, BUSY
    A17 K, BUSY
    A18 K, BUSY
    A19 K, BUSY
    %assign K K + 1
  %endrep
  %assign BUSY BUSY - 1
%endrep

%assign K 0
%rep 3
    B1 K
    B2 K
    %assign K K + 1
%endrep

%assign K 0
%rep 3
    C1 K
    C2 K
    C3 K
    C4 K
    C5 K
    %assign K K + 1
%endrep

%assign BUSY 1
%rep 2
  %assign K 0
  %rep 3
    D1 K, BUSY
    %assign K K + 1
  %endrep
  %assign BUSY BUSY - 1
%endrep

%assign BUSY 1
%rep 2
  %assign K 0
  %rep 3
    E1 K, BUSY
    E2 K, BUSY
    E3 K, BUSY
    E4 K, BUSY
    E5 K, BUSY
    E6 K, BUSY
    E7 K, BUSY
    E8 K, BUSY
    E9 K, BUSY
    E10 K, BUSY
    E11 K, BUSY
    E12 K, BUSY
    E13 K, BUSY
    E14 K, BUSY
    E15 K, BUSY
    E16 K, BUSY
    E17 K, BUSY
    E18 K, BUSY
    E19 K, BUSY
    E20 K, BUSY
    %assign K K + 1
  %endrep
  %assign BUSY BUSY - 1
%endrep

%assign K 0
%rep 3
    F1 K
    F2 K
    F3 K
    %assign K K + 1
%endrep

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

; #NM: CR0.TS and EM off, the count, the first saved IP
trap7:
    push bp
    mov bp, sp
    push ax
    cmp word [cs:fcnt], 0
    jne .more
    mov ax, [bp + 2]
    mov [cs:fip], ax
.more:
    inc word [cs:fcnt]
    cmp word [cs:fcnt], 4
    jae runaway
    smsw ax
    and al, 0xF3
    lmsw ax
    pop ax
    pop bp
    iret

; #MF: FNCLEX, the count, the first saved IP
trap16:
    push bp
    mov bp, sp
    push ax
    cmp word [cs:fcnt], 0
    jne .more
    mov ax, [bp + 2]
    mov [cs:fip], ax
.more:
    inc word [cs:fcnt]
    cmp word [cs:fcnt], 4
    jae runaway
    fnclex
    pop ax
    pop bp
    iret

runaway:
    mov ax, 0xDEAD
    out DATA_PORT, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

align 8
q5          dq 5.0
c2          dd 2.0
c3          dd 3.0
c4          dd 4.0
c7          dd 7.0
c0          dd 0.0
i9          dd 9
c55         dw 0, 0, 0x40B0, 0
w3          dw 3
w5          dw 5
cw37f       dw 0x037F
cw07f       dw 0x007F
unmask_ze   dw 0x037B
fcnt        dw 0
fip         dw 0
dref        dw 0
env         times 14 db 0
align 4
expect:
%rep 6
        dd 4.0, 7.0, 2.0, 1.0                   ; A1
        dd 6.0, 1.0, 7.0                        ; A2
        dd 2.0, 8.0                             ; A3
        dd 2.0, 2.0, 2.0, 7.0                   ; A4
        dd 1.0, 7.0, 8                          ; A5
        dd 7.0, 1.0, 2.0, 7.0, 5                ; A6
        dd 0x037F, 7.0, 2.0, 1.0                ; A7
        dd 0x3000, 3.0, 7.0                     ; A8
        dd 2.0, 1.0, 7.0, 1                     ; A9
        dd 7.0, 2.0, 1.0, 6                     ; A10
        dd 0x2800, 2.0, 1.0, 7.0                ; A11
        dd 2.0, 2.0, 1.0, 7.0                   ; A12
        dd 2.0, 1.0, 7.0                        ; A13
        dd 5.0, 1.0, 7.0                        ; A14
        dd 5.0, 2.0, 1.0, 7.0                   ; A15
        dd 0x00000000, 0x40080000, 7.0          ; A16
        dd 0x1234, 7.0, 2.0, 1.0                ; A17
        dd 0x4321, 2.0, 1.0, 7.0                ; A18
        dd 4.0, 7.0, 1.0, 2.0                   ; A19
%endrep
%rep 3
        dd 1, 2.0, 1.0, 7.0, 8                  ; B1
        dd 1, 4.0, 3.0, 7.0                     ; B2
%endrep
%rep 3
        dd 1, 0x2800, 0x7F800000, 2.0, 0.0, 8   ; C1
        dd 1, 0x2800, 1.0, 1.0, 0.0             ; C2
        dd 1, 0x3000, 3.0, 0.0                  ; C3
        dd 1, 0x3000, 1.0, 0.0, 6               ; C4
        dd 1, 0x3000, 0.0, 1.0                  ; C5
%endrep
%rep 6
        dd 0x01C90000, 0x000801C9               ; D1
%endrep
%rep 6
        dd 4.0, 1.0, 2.0, 7.0, 8                ; E1
        dd 3.0, 2.0, 7.0, 6                     ; E2
        dd 5.0, 2.0, 7.0, 5                     ; E3
        dd 3.0, 1.0, 2.0, 7.0, 0x4080           ; E4
        dd 0x1234, -2.0, 2.0, 7.0               ; E5
        dd 0x4321, 9.0, 1.0, 2.0, 7.0           ; E6
        dd 4.0, 1.0, 2.0, 7.0, 1                ; E7
        dd 4.0, 1.0, 2.0, 7.0, 6                ; E8
        dd 9.0, 2.0, 7.0, 7                     ; E9
        dd 2.0, 1.0, 4.0, 7.0                   ; E10
        dd 5.0, 7.0                             ; E11
        dd 12.0, 4.0, 1.0, 2.0                  ; E12
        dd 4.0, 1.0, 2.0, 7.0                   ; E13
        dd 0x2000, 4.0, 1.0, 2.0, 7.0           ; E14
        dd 0x007F, 8.0, 1.0, 2.0, 7.0           ; E15
        dd 4.0, 1.0, 2.0, 7.0, 8                ; E16
        dd 4.0, 5.5, 1.0, 2.0, 8                ; E17
        dd 0x01060000, 0x00080000               ; E18
        dd 0x11110011, 0x33332222, 2.0, 1.0, 7.0        ; E19
        dd 0x11110011, 0x33332222, 4.0, 1.0, 2.0, 7.0   ; E20
%endrep
%rep 3
        dd 1, 0x3000, 0.0, 1.0                  ; F1
        dd 1, 0x2800, 4.0, 1.0, 0.0             ; F2
        dd 1, 0x3000, 1.0, 0.0, 6               ; F3
%endrep
expect_end:
res     times 1200 dd 0x55555555
