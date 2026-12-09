; p2i_mfx.asm (P2i Lab, 2026-12-09): #MF before a waiting x87 instruction with CR0.NE=1 while an
; unmasked exception is pending. On a 486 (Intel: interrupt 16, the saved CS:EIP points to the waiting
; x87 instruction that was about to run) the instruction faults before it runs and runs once after
; the handler (FNCLEX, IRET); the no-wait forms (FNSTSW, FNSTCW, FNSTENV, FNSAVE, FNCLEX, FNINIT) do
; not fault. The pending exception comes from FLDCW (ZE flag already set, then unmasked) or from an
; FDIV by zero with ZE unmasked (raised at its end).
;   A  1-24  every memory group, the FPU idle with the exception pending (FNSTSW AX waits for it)
;   D 25-31  the no-wait forms, the same pending exception
;   B 32-38  right after the FLDCW (at once, behind FSQRT, after six NOPs)
;   C 39-53  FDIV 1/0 with ZE unmasked still running (39-48), then idle after FNSTSW AX (49-53)
;   E 54-55  nothing pending (the ZE flag masked): no fault
; Port E4, per case: C000h + case, then three words: the fault count right after the instruction
; (low byte) and after a following FWAIT (high byte); the saved IP of the first fault (0: none); the
; TOP field of the status word at the end (bits 13:11). Then the error count. Status E0: 01 when
; every word is the 486's, else FF. z486 at 0615b00 runs the waiting memory forms with the exception
; pending (#MF only at the next FWAIT; FLDCW 037F, FLDENV, FRSTOR clear it: no #MF at all): A, B and C
; fail there but the controls 47 (FWAIT) and 48 (FLD ST0); a store or an m80 load / FLDCW behind a
; running instruction (34, 36, 37, 40, 43-45) may pass by the phase of its wait loop. D and E pass.
BITS 16
org 0
STATUS_PORT equ 0xE0
OUT_PORT    equ 0xE4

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
    mov word [errs], 0
    jmp cases

; put_cmp: AX to port E4, one more error when AX differs from DX
put_cmp:
    out OUT_PORT, ax
    cmp ax, dx
    je .ok
    inc word [errs]
.ok:
    ret

%macro CLR 0
    mov byte [fault_seen], 0
    mov word [fault_ip], 0
%endmacro
; SETZE: ZE set and masked (FDIV 1/0), nothing pending; ST0 +inf, ST1 0, TOP 6
%macro SETZE 0
    fninit
    fldz
    fld1
    fdiv st0, st1
    CLR
%endmacro
; NOW: SETZE, ST0 2.0 (TOP 5), FLDCW unmasks ZE: pending; the next instruction comes at once
%macro NOW 0
    SETZE
    fld dword [real_2_0]
    fldcw word [unmask_ze]
%endmacro
; PEND: NOW, then FNSTSW AX (no wait) waits for the FPU: idle with the exception pending
%macro PEND 0
    NOW
    fnstsw ax
%endmacro
; SLOW: SETZE, ST0 sqrt 2 (TOP 5) with FSQRT running, the FLDCW behind it
%macro SLOW 0
    SETZE
    fld dword [real_2_0]
    fsqrt
    fldcw word [unmask_ze]
%endmacro
; DIVZ: ZE unmasked, FDIV 1/0 raises it at its end (still running after this); TOP 6
%macro DIVZ 0
    fninit
    fldcw word [unmask_ze]
    fldz
    fld1
    CLR
    fdiv st0, st1
%endmacro
%macro CASE 1
    mov ax, 0xC000 + %1
    out OUT_PORT, ax
%endmacro
; CHECK counts, ip (a label, FW: the FWAIT below, 0: no fault), top
%macro CHECK 3
    mov al, [fault_seen]
%%fw:
    fwait
    mov ah, [fault_seen]
    mov dx, %1
    call put_cmp
    mov ax, [fault_ip]
%ifidn %2, FW
    mov dx, %%fw
%else
    mov dx, %2
%endif
    call put_cmp
    fnstsw ax
    and ax, 0x3800
    mov dx, (%3) << 11
    call put_cmp
    fninit
%endmacro

cases:
; ---------------------------------------------------------------- A: FPU idle, exception pending
    CASE 1
    PEND
L01: fld dword [real_2_0]                    ; D9 /0
    CHECK 0x0101, L01, 4
    CASE 2
    PEND
L02: fld qword [real64_2_0]                  ; DD /0
    CHECK 0x0101, L02, 4
    CASE 3
    PEND
L03: fld tword [real80_2_0]                  ; DB /5
    CHECK 0x0101, L03, 4
    CASE 4
    PEND
L04: fild word [int16_3]                     ; DF /0
    CHECK 0x0101, L04, 4
    CASE 5
    PEND
L05: fild dword [int32_3]                    ; DB /0
    CHECK 0x0101, L05, 4
    CASE 6
    PEND
L06: fild qword [int64_3]                    ; DF /5
    CHECK 0x0101, L06, 4
    CASE 7
    PEND
L07: fbld tword [bcd_3]                      ; DF /4
    CHECK 0x0101, L07, 4
    CASE 8
    PEND
L08: fadd dword [real_2_0]                   ; D8 /0
    CHECK 0x0101, L08, 5
    CASE 9
    PEND
L09: fmul qword [real64_2_0]                 ; DC /1
    CHECK 0x0101, L09, 5
    CASE 10
    PEND
L10: fiadd word [int16_3]                    ; DE /0
    CHECK 0x0101, L10, 5
    CASE 11
    PEND
L11: fimul dword [int32_3]                   ; DA /1
    CHECK 0x0101, L11, 5
    CASE 12
    PEND
L12: fcom dword [real_2_0]                   ; D8 /2
    CHECK 0x0101, L12, 5
    CASE 13
    PEND
L13: fcomp qword [real64_2_0]                ; DC /3
    CHECK 0x0101, L13, 6
    CASE 14
    PEND
L14: ficom word [int16_3]                    ; DE /2
    CHECK 0x0101, L14, 5
    CASE 15
    PEND
L15: fst dword [dst]                         ; D9 /2
    CHECK 0x0101, L15, 5
    CASE 16
    PEND
L16: fstp qword [dst]                        ; DD /3
    CHECK 0x0101, L16, 6
    CASE 17
    PEND
L17: fstp tword [dst]                        ; DB /7
    CHECK 0x0101, L17, 6
    CASE 18
    PEND
L18: fist word [dst]                         ; DF /2
    CHECK 0x0101, L18, 5
    CASE 19
    PEND
L19: fist dword [dst]                        ; DB /2
    CHECK 0x0101, L19, 5
    CASE 20
    PEND
L20: fistp qword [dst]                       ; DF /7
    CHECK 0x0101, L20, 6
    CASE 21
    PEND
L21: fbstp tword [dst]                       ; DF /6
    CHECK 0x0101, L21, 6
    CASE 22
    PEND
L22: fldcw word [mask_all]                   ; D9 /5
    CHECK 0x0101, L22, 5
    CASE 23
    PEND
L23: fldenv [env_img]                        ; D9 /4 (CW 037F, SW 0: TOP 0)
    CHECK 0x0101, L23, 0
    CASE 24
    PEND
L24: frstor [save_img]                       ; DD /4 (the same, every register empty)
    CHECK 0x0101, L24, 0
; ---------------------------------------------------------------- D: no-wait forms, no fault there
    CASE 25
    PEND
    fnstsw ax                                ; DF E0: the FWAIT faults
    CHECK 0x0100, FW, 5
    CASE 26
    PEND
    fnstcw word [dst]                        ; D9 /7
    CHECK 0x0100, FW, 5
    CASE 27
    PEND
    fnstsw word [dst]                        ; DD /7
    CHECK 0x0100, FW, 5
    CASE 28
    PEND
    fnstenv [env_buf]                        ; D9 /6 (masks every exception), then FNCLEX
    fnclex
    CHECK 0x0000, 0, 5
    CASE 29
    PEND
    fnsave [save_buf]                        ; DD /6 (then as FNINIT)
    CHECK 0x0000, 0, 0
    CASE 30
    PEND
    fnclex                                   ; DB E2
    CHECK 0x0000, 0, 5
    CASE 31
    PEND
    fninit                                   ; DB E3
    CHECK 0x0000, 0, 0
; ---------------------------------------------------------------- B: right after the FLDCW
    CASE 32
    NOW
L32: fld dword [real_2_0]
    CHECK 0x0101, L32, 4
    CASE 33
    NOW
L33: fadd dword [real_2_0]
    CHECK 0x0101, L33, 5
    CASE 34
    NOW
L34: fstp dword [dst]
    CHECK 0x0101, L34, 6
    CASE 35
    SLOW
L35: fld dword [real_2_0]
    CHECK 0x0101, L35, 4
    CASE 36
    SLOW
L36: fist word [dst]
    CHECK 0x0101, L36, 5
    CASE 37
    SLOW
L37: fld tword [real80_2_0]
    CHECK 0x0101, L37, 4
    CASE 38
    SLOW
    nop
    nop
    nop
    nop
    nop
    nop
L38: fld dword [real_2_0]
    CHECK 0x0101, L38, 4
; ---------------------------------------------------------------- C: FDIV 1/0 with ZE unmasked
    CASE 39
    DIVZ
L39: fld dword [real_2_0]
    CHECK 0x0101, L39, 5
    CASE 40
    DIVZ
L40: fst dword [dst]
    CHECK 0x0101, L40, 6
    CASE 41
    DIVZ
L41: fadd qword [real64_2_0]
    CHECK 0x0101, L41, 6
    CASE 42
    DIVZ
L42: fild word [int16_3]
    CHECK 0x0101, L42, 5
    CASE 43
    DIVZ
L43: fldcw word [unmask_ze]
    CHECK 0x0101, L43, 6
    CASE 44
    DIVZ
L44: fstp tword [dst]
    CHECK 0x0101, L44, 7
    CASE 45
    DIVZ
L45: fistp dword [dst]
    CHECK 0x0101, L45, 7
    CASE 46
    DIVZ
L46: fcom dword [real_2_0]
    CHECK 0x0101, L46, 6
    CASE 47
    DIVZ
L47: fwait                                   ; control: FWAIT
    CHECK 0x0101, L47, 6
    CASE 48
    DIVZ
L48: fld st0                                 ; control: a register form
    CHECK 0x0101, L48, 5
    CASE 49
    DIVZ
    fnstsw ax
L49: fld dword [real_2_0]
    CHECK 0x0101, L49, 5
    CASE 50
    DIVZ
    fnstsw ax
L50: fst dword [dst]
    CHECK 0x0101, L50, 6
    CASE 51
    DIVZ
    fnstsw ax
L51: fld tword [real80_2_0]
    CHECK 0x0101, L51, 5
    CASE 52
    DIVZ
    fnstsw ax
L52: fldcw word [unmask_ze]
    CHECK 0x0101, L52, 6
    CASE 53
    DIVZ
    fnstsw ax
L53: fimul word [int16_3]                    ; DE /1
    CHECK 0x0101, L53, 6
; ---------------------------------------------------------------- E: nothing pending
    CASE 54
    fninit
    fld1
    CLR
    fldcw word [unmask_ze]
    fld dword [real_2_0]
    CHECK 0x0000, 0, 6
    CASE 55
    SETZE
    fld dword [real_2_0]                     ; ZE set but masked
    CHECK 0x0000, 0, 5

    mov ax, [errs]
    out OUT_PORT, ax
    mov al, 0x01
    cmp word [errs], 0
    je report
    mov al, 0xFF
report:
    out STATUS_PORT, al
    hlt
    jmp $

; #MF: count, the saved IP of the first fault, FNCLEX, IRET (more than three faults in a case: stop)
fpu_fault:
    push bp
    mov bp, sp
    push ax
    cmp byte [cs:fault_seen], 0
    jne .more
    mov ax, [bp + 2]
    mov [cs:fault_ip], ax
.more:
    inc byte [cs:fault_seen]
    cmp byte [cs:fault_seen], 4
    jae runaway
    fnclex
    pop ax
    pop bp
    iret
runaway:
    mov ax, 0xDEAD
    out OUT_PORT, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

align 8
real_2_0:   dd 0x40000000
align 8
real64_2_0: dq 0x4000000000000000
real80_2_0: dq 0x8000000000000000
            dw 0x4000
int16_3:    dw 3
int32_3:    dd 3
align 8
int64_3:    dq 3
bcd_3:      db 3, 0, 0, 0, 0, 0, 0, 0, 0, 0
unmask_ze:  dw 0x037b
mask_all:   dw 0x037f
; 16-bit real-mode environment: CW, SW, TW, IP, IP19:16|opcode, DP, DP19:16
env_img:    dw 0x037f, 0x0000, 0xffff, 0, 0, 0, 0
save_img:   dw 0x037f, 0x0000, 0xffff, 0, 0, 0, 0
            times 80 db 0
align 16
dst:        times 16 db 0
env_buf:    times 32 db 0
save_buf:   times 112 db 0
fault_ip:   dw 0
errs:       dw 0
fault_seen: db 0
