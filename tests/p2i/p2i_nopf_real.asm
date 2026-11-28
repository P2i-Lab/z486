; p2i_nopf_real.asm - P2i Lab: CALL / JMP r/m (FF /2, /3, /4, /5) in real mode, every form,
; with self-modifying code, faults, single-step traps and interrupts (lot r1, change "nopf",
; edit_r1_nopf.py, timing study 6 cj-6)
;
; The changed core stops the sequential prefetch from the issue of FF /2-/5 to its flush (the
; fall-through of these instructions is never executed). Nothing architectural may change. This
; program runs every real-mode form and sends what it sees to port E4 (32-bit OUTs, values
; zero-extended); nothing sent to E4 depends on timing, so base7 and the changed core must send
; the same words. Cycle counts go to port 80h (not compared; the bench's counter is port FCh).
; Judged here (Intel486 PRM, CALL / JMP; 2.3 "prefetched instructions are discarded"; 12.2.3 self-
; modifying code: a jump after the store; real-address mode #GP for an operand word beyond FFFFh,
; while a far pointer's word wholly past FFFFh wraps to offset 0000h, as the real CPU does (cases
; 603-606); #UD for CALL / JMP FAR with a register operand and for LOCK with CALL / JMP; single-
; step trap after each instruction that starts with TF set):
;   1xx near CALL: case, return address seen - expected (0), bytes pushed, run count (1), SP after
;       - SP before (0), the high word of a 32-bit return address (0, or DEAD)
;   2xx near JMP: case, SP before - SP at the target (0), run count (1), SP after - before (0)
;   3xx far CALL / JMP: case, return IP seen - expected, bytes pushed, run count, SP after - before,
;       pushed CS - CS, CS in the callee - expected, high word of a 32-bit EIP; then the high word
;       of a 32-bit CS slot (reported only)
;   38x / 39x / 1Fx: targets equal to the instruction after the CALL / JMP
;   4xx #UD: case, count (1), saved IP - the instruction's first byte (0), SP at the fault - before
;   5xx INC / DEC / PUSH r/m (FF /0 /1 /6, no flag): case, result
;   6xx #GP: case, count (1), saved IP - instruction (0), SP at the fault - before (0), fallback
;       runs (0); the wrap cases 603 and 606: case, #GP count (0), runs through the wrapped
;       pointer (1), runs through an unwrapped one (0)
;   7xx self-modifying code: case, the value the patched code produced
;   8xx single-step: each trapped IP (the handler), then the trap count and mismatches
;   9xx INTR sweep: interrupts taken, interrupted boundaries that were not valid (0)
;   FFF end: error count, first failing case
; Status port E0: 01 when the error count is 0, FFh otherwise or on a fall-through / stray INT 3.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
SIG_PORT    equ 0xE8            ; 1: raise INTR after the delay of port ECh
SIGDLY_PORT equ 0xEC            ; INTR delay in cycles (low 16 bits)
TIME_PORT   equ 0x80
CYCLE_PORT  equ 0xFC
SP0         equ 0xF000
ISW_N       equ 90              ; interrupts in the sweep (delays 1..90 cycles)
PERF_N      equ 100

%macro EMIT 1                   ; send a 16-bit value to E4 as a zero-extended dword
    push ax
    mov ax, %1
    call emit_ax
    pop ax
%endmacro

%macro TSTART 0
    push eax
    in eax, CYCLE_PORT
    mov [t0], eax
    pop eax
%endmacro

%macro TSTOP 1
    push eax
    in eax, CYCLE_PORT
    sub eax, [t0]
    push eax
    mov eax, 0x8000 + %1
    out TIME_PORT, eax
    pop eax
    out TIME_PORT, eax
    pop eax
%endmacro

; ---------------------------------------------------------------- near CALL / JMP cases
%macro CALLCASE 3+              ; case, bytes pushed (2 or 4), the CALL (to callee16 / callee32)
    mov word [case_id], %1
    mov word [exp_delta], %2
    mov word [exp_ret], %%r
    mov word [ret_seen], 0xDEAD
    mov word [ret_hi], 0xDEAD
    mov word [sp_seen], 0xDEAD
    mov word [hit], 0
    mov [sp_before], sp
    %3
%%r:
    mov [sp_after], sp
    call report_call
%endmacro

%macro JMPCASE 2+               ; case, the JMP (to jt16); the target jumps back through [back]
    mov word [case_id], %1
    mov word [back], %%r
    mov word [sp_seen], 0xDEAD
    mov word [hit], 0
    mov [sp_before], sp
    %2
    jmp fell_through
%%r:
    mov [sp_after], sp
    call report_jmp
%endmacro

; far CALL: case, bytes pushed (4 or 8), expected CS in the callee (cs or [cs1]), the CALL
%macro FARCASE 4+
    mov word [case_id], %1
    mov word [exp_delta], %2
    mov word [exp_ret], %%r
    mov ax, %3
    mov [exp_cs], ax
    mov word [ret_seen], 0xDEAD
    mov word [ret_hi], 0xDEAD
    mov word [cs_seen], 0xDEAD
    mov word [cs_hi], 0xDEAD
    mov word [cs_now], 0xDEAD
    mov word [sp_seen], 0xDEAD
    mov word [hit], 0
    mov [sp_before], sp
    %4
%%r:
    mov [sp_after], sp
    call report_far
%endmacro

; far JMP: case, expected CS at the target (cs or [cs1]), the JMP (to jf_t); back via [fp_back]
%macro FJMPCASE 3+
    mov word [case_id], %1
    mov word [fp_back], %%r
    mov [fp_back + 2], cs
    mov ax, %2
    mov [exp_cs], ax
    mov word [cs_now], 0xDEAD
    mov word [sp_seen], 0xDEAD
    mov word [hit], 0
    mov [sp_before], sp
    %3
    jmp fell_through
%%r:
    mov [sp_after], sp
    call report_fjmp
%endmacro

; target = the instruction right after the CALL / JMP: case, kind, bytes pushed
;   kind 1 CALL AX  2 CALL [m]  3 66 CALL EAX  4 66 CALL [m32]  5 CALL FAR [m]  6 66 CALL FAR [m]
;        7 JMP AX   8 JMP [m]   9 JMP FAR [m] 10 66 JMP [m32]
%macro FTCASE 3
    mov word [case_id], %1
    mov [sp_before], sp
    mov word [ft_p], %%n
    mov word [ft_fp], %%n
    mov [ft_fp + 2], cs
    mov word [ft_p32], %%n
    mov word [ft_p32 + 2], 0
    mov word [ft_fp32], %%n
    mov word [ft_fp32 + 2], 0
    mov [ft_fp32 + 4], cs
    mov word [hit], 0
    mov ax, %%n
    movzx eax, ax
%if %2 == 1
    call ax
%elif %2 == 2
    call [ft_p]
%elif %2 == 3
    call eax
%elif %2 == 4
    call dword [ft_p32]
%elif %2 == 5
    call far [ft_fp]
%elif %2 == 6
    call far dword [ft_fp32]
%elif %2 == 7
    jmp ax
%elif %2 == 8
    jmp [ft_p]
%elif %2 == 9
    jmp far [ft_fp]
%else
    jmp dword [ft_p32]
%endif
%%n:
    inc word [hit]
    mov ax, [sp_before]
    sub ax, sp                      ; bytes pushed
    mov [ft_delta], ax
    mov bx, sp
    mov dx, [bx]                    ; the low word of the pushed return address (CALL forms)
    mov [ret_seen], dx
    mov sp, [sp_before]
    mov word [exp_ret], %%n
    mov word [exp_delta], %3
    call report_ft
%endmacro

; #UD: case, the instruction (one statement); the handler skips it
%macro UDCASE 2+
    mov word [case_id], %1
    mov word [ud_count], 0
    mov word [ud_len], %%b - %%a
    mov word [ud_at], %%a
    mov word [ud_ip], 0xDEAD
    mov [sp_before], sp
%%a:
    %2
%%b:
    call report_ud
%endmacro

; #UD with a LOCK prefix and a disp16 operand: case, ModR/M, the word operand
%macro UDLOCK 3
    mov word [case_id], %1
    mov word [ud_count], 0
    mov word [ud_len], %%b - %%a
    mov word [ud_at], %%a
    mov word [ud_ip], 0xDEAD
    mov [sp_before], sp
%%a:
    db 0xF0, 0xFF, %2
    dw %3
%%b:
    call report_ud
%endmacro

; #GP: case, the instruction (one statement, its operand beyond ES:FFFF)
%macro GPCASE 2+
    mov word [case_id], %1
    mov word [gp_count], 0
    mov word [gp_nf], 0
    mov word [gp_resume], %%after
    mov word [gp_at], %%at
    mov word [gp_ip], 0xDEAD
    mov [sp_before], sp
%%at:
    %2
%%after:
    mov sp, [sp_before]
    call report_gp
%endmacro

; a far pointer at the segment end whose selector word wraps to offset 0000h: no #GP, the transfer
; through the wrapped pointer reaches gp_nofault once (one statement, as GPCASE)
%macro WRAPCASE 2+
    mov word [case_id], %1
    mov word [gp_count], 0
    mov word [gp_nf], 0
    mov word [gp_nw], 0
    mov word [gp_resume], %%after
    mov word [gp_rfar], %%after
    mov [gp_rfar + 2], cs
    mov word [gp_at], %%at
    mov word [gp_ip], 0xDEAD
    mov [sp_before], sp
%%at:
    %2
%%after:
    mov sp, [sp_before]
    call report_wrap
%endmacro

; self-modifying code 1: case, the target routine (its first instruction MOV AX, imm16 is
; patched), NOPs between the store and the transfer, the transfer (one statement). A CALL returns
; to %%r, a JMP target jumps back to it; AX = 0 if the target did not run.
%macro SMC1 4+
    mov word [case_id], %1
    mov word [back], %%r
    mov word [fp_back], %%r
    mov [fp_back + 2], cs
    xor ax, ax
    mov word [%2 + 1], (0x1000 + %1) & 0xFFFF
    times %3 nop
    %4
%%r:
    EMIT [case_id]
    call emit_ax
    cmp ax, (0x1000 + %1) & 0xFFFF
    je %%ok
    call note_bad
%%ok:
%endmacro

; self-modifying code 2: the target is the instruction right after the transfer, patched just
; before it: case, kind (1 CALL [m] 2 CALL BX 3 JMP [m] 4 JMP BX 5 CALL FAR [m] 6 JMP FAR [m])
%macro SMC2 2
    mov word [case_id], %1
    mov [sp_before], sp
    mov word [g2_p], %%i
    mov word [g2_fp], %%i
    mov [g2_fp + 2], cs
    mov bx, %%i
    mov byte [%%i + 1], 0x40 + %2
%if %2 == 1
    call [g2_p]
%elif %2 == 2
    call bx
%elif %2 == 3
    jmp [g2_p]
%elif %2 == 4
    jmp bx
%elif %2 == 5
    call far [g2_fp]
%else
    jmp far [g2_fp]
%endif
%%i:
    mov al, 0x00                    ; B0 ib: the immediate was just patched
    mov sp, [sp_before]
    EMIT [case_id]
    movzx ax, al
    call emit_ax
    cmp ax, 0x40 + %2
    je %%ok
    call note_bad
%%ok:
%endmacro

; self-modifying code 3: the callee stores into code beyond the return address and returns (or
; the JMP target stores into the code after the JMP and jumps back to it): case, NOP bytes
; between the return address and the patched MOV AL, kind (1 CALL [m] 2 CALL DI 3 CALL FAR [m]
; 4 JMP [m])
%macro SMC3 3
    mov word [case_id], %1
    mov word [g3_ptr], %%m + 1
    mov byte [g3_val], 0x80 + (%1 & 0x7F)
    mov word [g3_back], %%r
    mov di, g3fn
    xor ax, ax
%if %3 == 1
    call [p_g3fn]
%elif %3 == 2
    call di
%elif %3 == 3
    call far [fp_g3fnf]
%else
    jmp [p_g3jn]
%endif
%%r:
    times %2 nop
%%m:
    mov al, 0x00                    ; B0 ib: the callee stored g3_val into the immediate
    EMIT [case_id]
    movzx ax, al
    call emit_ax
    cmp al, [g3_val]
    je %%ok
    call note_bad
%%ok:
%endmacro

; self-modifying code 4: the CALL's own push writes the immediate of the MOV that follows (SS = CS,
; SP pointing into the code); the callee jumps there: case, NOP bytes, kind (1 CALL [m] 2 CALL BX
; 3 CALL FAR [m])
%macro SMC4 3
    mov word [case_id], %1
    mov [save_sp], sp
    mov word [g4_dest], %%m
    mov bx, g4fn
%if %3 == 3
    mov sp, %%m + 6                 ; CS -> %%m+4, IP -> %%m+2: the dword immediate of MOV EAX
%else
    mov sp, %%m + 3                 ; IP -> %%m+1: the immediate of MOV AX
%endif
%if %3 == 1
    call [p_g4fn]
%elif %3 == 2
    call bx
%else
    call far [fp_g4fnf]
%endif
%%r:
    jmp fell_through                ; never runs: the callee jumps to %%m
    times %2 nop
    align 4, nop
%%m:
%if %3 == 3
    db 0x66, 0xB8                   ; MOV EAX, imm32
    dd 0
%else
    db 0xB8                         ; MOV AX, imm16
    dw 0
%endif
    mov sp, [save_sp]
    EMIT [case_id]
    call emit_ax
%if %3 == 3
    push eax
    shr eax, 16
    call emit_ax
    mov dx, cs
    cmp ax, dx
    pop eax
    jne %%bad
%endif
    cmp ax, %%r
    je %%ok
%%bad:
    call note_bad
%%ok:
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, SP0
    xor ax, ax
    mov fs, ax
    mov word [fs:0x01*4], db_handler
    mov [fs:0x01*4 + 2], cs
    mov word [fs:0x03*4], stray_int3
    mov [fs:0x03*4 + 2], cs
    mov word [fs:0x06*4], ud_handler
    mov [fs:0x06*4 + 2], cs
    mov word [fs:0x0D*4], gp_handler
    mov [fs:0x0D*4 + 2], cs
    mov word [fs:0x20*4], int_handler
    mov [fs:0x20*4 + 2], cs
    mov word [errors], 0
    mov word [first_bad], 0
    mov ax, cs
    inc ax
    mov [cs1], ax                   ; a code segment 16 bytes higher: offsets 16 lower
    ; far pointers that hold CS
    mov ax, cs
    mov [fp_c + 2], ax
    mov [fp_cx + 2], ax
    mov [fp_cl + 2], ax
    mov [fp_c32 + 4], ax
    mov [fp_c32x + 4], ax
    mov [fp_j + 2], ax
    mov [fp_jx + 2], ax
    mov [fp_j32 + 4], ax
    mov [fp_ch5 + 2], ax
    mov [fp_smc_cf + 2], ax
    mov [fp_smc_jf + 2], ax
    mov [fp_g3fnf + 2], ax
    mov [fp_g4fnf + 2], ax
    mov [fp_h4 + 2], ax
    mov [fp_h5 + 2], ax
    mov [fp32_h8 + 4], ax
    mov [fp_ic + 2], ax
    mov [fp_id + 2], ax
    mov [fp_perf_c + 2], ax
    mov [fp_perf_j + 2], ax
    mov ax, [cs1]
    mov [fp_c1 + 2], ax
    mov [fp_j1 + 2], ax

    ; ---------------------------------------------------------------- 1xx near CALL
    mov ax, callee16
    CALLCASE 0x101, 2, call ax
    mov si, callee16
    CALLCASE 0x102, 2, call si
    CALLCASE 0x103, 2, call [p_c16]
    mov bx, p_c16
    CALLCASE 0x104, 2, call [bx]
    mov bp, p_c16 - 0x10
    mov si, 0x0C
    CALLCASE 0x105, 2, call [bp + si + 4]
    mov ax, cs
    dec ax
    mov es, ax                      ; ES base 16 bytes lower
    mov di, p_c16 + 16
    CALLCASE 0x106, 2, call [es:di]
    mov ax, cs
    mov es, ax
    CALLCASE 0x107, 2, call [cs:p_c16x]
    mov ebx, p_c16 - 6
    mov eax, 3
    CALLCASE 0x108, 2, call word [ebx + eax*2]
    mov eax, callee32
    CALLCASE 0x109, 4, call eax
    CALLCASE 0x10A, 4, call dword [p_c32]
    CALLCASE 0x10B, 4, call dword [p_c32x]
    mov bx, p_c16l - 2
    mov si, 2
    CALLCASE 0x10C, 2, call [bx + si]          ; the pointer across a 16-byte line
    FTCASE 0x1F1, 1, 2
    FTCASE 0x1F2, 2, 2
    FTCASE 0x1F3, 3, 4
    FTCASE 0x1F4, 4, 4

    ; ---------------------------------------------------------------- 2xx near JMP
    mov ax, jt16
    JMPCASE 0x201, jmp ax
    mov di, jt16
    JMPCASE 0x202, jmp di
    JMPCASE 0x203, jmp [p_j16]
    mov bx, p_j16 - 2
    mov si, 2
    JMPCASE 0x204, jmp [bx + si]
    JMPCASE 0x205, jmp [cs:p_j16x]
    mov bp, p_j16
    JMPCASE 0x206, jmp [bp]
    mov eax, jt16
    JMPCASE 0x207, jmp eax
    JMPCASE 0x208, jmp dword [p_j32]
    mov ebx, p_j16 - 12
    mov ecx, 3
    JMPCASE 0x209, jmp word [ebx + ecx*4]
    mov di, ch3
    mov eax, ch5
    mov bx, p_ch7
    JMPCASE 0x20A, jmp [p_ch1]                 ; a chain of eight
    FTCASE 0x2F1, 7, 0
    FTCASE 0x2F2, 8, 0
    FTCASE 0x2F3, 10, 0

    ; ---------------------------------------------------------------- 3xx far CALL / JMP
    FARCASE 0x301, 4, cs, call far [fp_c]
    FARCASE 0x302, 4, [cs1], call far [fp_c1]
    mov bx, fp_cx
    FARCASE 0x303, 4, cs, call far [bx]        ; the pointer across a dword
    mov di, fp_cl
    FARCASE 0x304, 4, cs, call far [es:di]     ; the pointer across a 16-byte line
    FARCASE 0x305, 8, cs, call far dword [fp_c32]
    FARCASE 0x306, 8, cs, call far dword [fp_c32x]
    FJMPCASE 0x311, cs, jmp far [fp_j]
    FJMPCASE 0x312, [cs1], jmp far [fp_j1]
    mov bx, fp_jx
    FJMPCASE 0x313, cs, jmp far [bx]
    FJMPCASE 0x314, cs, jmp far dword [fp_j32]
    FTCASE 0x3F1, 5, 4
    FTCASE 0x3F2, 6, 8
    FTCASE 0x3F3, 9, 0

    ; ---------------------------------------------------------------- 4xx #UD
    UDCASE 0x401, db 0xFF, 0xD8                ; FF /3, mod 3: CALL FAR AX
    UDCASE 0x402, db 0xFF, 0xE9                ; FF /5, mod 3: JMP FAR CX
    UDCASE 0x403, db 0x66, 0xFF, 0xDB          ; 66 FF /3, mod 3
    UDCASE 0x404, db 0x26, 0xFF, 0xEE          ; ES: FF /5, mod 3
    UDLOCK 0x405, 0x16, p_c16                  ; LOCK CALL [m]
    UDLOCK 0x406, 0x26, p_j16                  ; LOCK JMP [m]
    UDLOCK 0x407, 0x1E, fp_c                   ; LOCK CALL FAR [m]
    UDLOCK 0x408, 0x2E, fp_j                   ; LOCK JMP FAR [m]
    UDCASE 0x409, db 0xF0, 0xFF, 0xD0          ; LOCK CALL AX
    UDCASE 0x40A, db 0xFF, 0xF8                ; FF /7, mod 3 (no flag)
    UDCASE 0x40B, db 0xFF, 0x3E, 0x00, 0x00    ; FF /7 [0000] (no flag)

    ; ---------------------------------------------------------------- 5xx FF /0 /1 /6 (no flag)
    mov word [cnt16], 0x7FFF
    mov word [case_id], 0x501
    inc word [cnt16]
    EMIT [case_id]
    EMIT [cnt16]
    cmp word [cnt16], 0x8000
    je c501_ok
    call note_bad
c501_ok:
    mov word [case_id], 0x502
    dec word [cnt16]
    dec word [cnt16]
    EMIT [case_id]
    EMIT [cnt16]
    cmp word [cnt16], 0x7FFE
    je c502_ok
    call note_bad
c502_ok:
    mov word [case_id], 0x503
    mov ax, 0x1234
    db 0xFF, 0xC0                   ; INC AX (FF /0)
    db 0xFF, 0xC0
    EMIT [case_id]
    call emit_ax
    cmp ax, 0x1236
    je c503_ok
    call note_bad
c503_ok:
    mov word [case_id], 0x504
    mov cx, 0x1000
    db 0xFF, 0xC9                   ; DEC CX (FF /1)
    EMIT [case_id]
    EMIT cx
    cmp cx, 0x0FFF
    je c504_ok
    call note_bad
c504_ok:
    mov word [case_id], 0x505
    mov word [val16], 0xBEEF
    push word [val16]               ; FF /6
    pop ax
    EMIT [case_id]
    call emit_ax
    cmp ax, 0xBEEF
    je c505_ok
    call note_bad
c505_ok:
    mov word [case_id], 0x506
    mov si, 0xCAFE
    db 0xFF, 0xF6                   ; PUSH SI (FF /6)
    pop ax
    EMIT [case_id]
    call emit_ax
    cmp ax, 0xCAFE
    je c506_ok
    call note_bad
c506_ok:
    mov word [case_id], 0x507
    mov dword [val32], 0x13579BDF
    push dword [val32]              ; 66 FF /6
    pop eax
    EMIT [case_id]
    call emit_ax
    shr eax, 16
    call emit_ax
    cmp ax, 0x1357
    je c507_ok
    call note_bad
c507_ok:
    mov word [case_id], 0x508
    mov dword [val32], 0x0000FFFF
    inc dword [val32]               ; 66 FF /0
    EMIT [case_id]
    EMIT [val32 + 2]
    cmp word [val32 + 2], 1
    je c508_ok
    call note_bad
c508_ok:

    ; ---------------------------------------------------------------- 6xx #GP beyond FFFFh
    mov ax, cs
    add ax, 0x2000
    mov es, ax                      ; ES base 30000h; ES:FFFF + 1 = linear 40000h = FS:0
    mov bx, es
    add bx, 0x1000
    mov fs, bx
    ; fallbacks: what a read that did not fault would find
    mov ax, gp_nofault
    mov [es:0xFFFF], al
    mov [fs:0], ah
    GPCASE 0x601, call [es:0xFFFF]
    GPCASE 0x602, jmp [es:0xFFFF]
    ; Cases 603-606: far pointers at the segment end, as the real CPU does them (SingleStepTests
    ; 80386 real-mode data, each case's bytes, registers and RAM checked: with the pointer at
    ; FFFEh, C4.MOO[909], C5.MOO[901], FF.3.MOO[598], FF.5.MOO[592], 0FB2.MOO[1890],
    ; 0FB4.MOO[1874] and 0FB5.MOO[1882] load the selector from offset 0000h, the 16-bit wrap of
    ; the second read, without a fault; with the pointer at FFFDh, the selector word across
    ; FFFFh, C4.MOO[1567], FF.3.MOO[1988], FF.5.MOO[1986] and 62.MOO[168] raise #GP). The
    ; manual's "any part of the operand" rule holds for each word, as for the stack.
    ; Wrap cases: ES:0000 holds CS (the transfer reaches gp_nofault) and FS:0, the selector a read
    ; at ES:10000h would find, CS + 1 (it would reach gp_nowrap). #GP cases: every read that did
    ; not fault, wrapped or not, would reach gp_nofault.
    mov [es:0], cs
    mov ax, cs
    inc ax
    mov [fs:0], ax
    mov word [es:0xFFFE], gp_nofault
    WRAPCASE 0x603, call far [es:0xFFFE]
    mov word [es:0xFFFD], gp_nofault
    mov ax, cs
    mov [es:0xFFFF], al
    mov [fs:0], ah
    mov [es:0], ah
    GPCASE 0x604, jmp far [es:0xFFFD]
    ; a near CALL through a dword at FFFDh: one operand across FFFFh
    mov word [es:0xFFFD], gp_nofault
    mov byte [es:0xFFFF], 0
    mov byte [fs:0], 0
    mov byte [es:0], 0
    GPCASE 0x605, call dword [es:0xFFFD]
    ; m16:32 at FFFCh: the offset dword fits, the selector at 10000h wraps to ES:0000 (the rule of
    ; the 16-bit cases; the data has no case of this form)
    mov dword [es:0xFFFC], gp_nofault
    mov [es:0], cs
    mov ax, cs
    inc ax
    mov [fs:0], ax
    WRAPCASE 0x606, jmp far dword [es:0xFFFC]
    mov ax, cs
    mov es, ax
    xor ax, ax
    mov fs, ax

    ; ---------------------------------------------------------------- 7xx self-modifying code
    ; 1: the target stored just before the transfer (0, 1, 3 NOPs between)
    SMC1 0x701, smc_c, 0, call [p_smc_c]
    SMC1 0x702, smc_c, 1, call [p_smc_c]
    SMC1 0x703, smc_c, 3, call [p_smc_c]
    mov bx, smc_c
    SMC1 0x704, smc_c, 0, call bx
    mov bx, smc_c
    SMC1 0x705, smc_c, 3, call bx
    SMC1 0x706, smc_j, 0, jmp [p_smc_j]
    SMC1 0x707, smc_j, 3, jmp [p_smc_j]
    mov si, smc_j
    SMC1 0x708, smc_j, 0, jmp si
    mov si, smc_j
    SMC1 0x709, smc_j, 1, jmp si
    SMC1 0x70A, smc_cf, 0, call far [fp_smc_cf]
    SMC1 0x70B, smc_cf, 3, call far [fp_smc_cf]
    SMC1 0x70C, smc_jf, 0, jmp far [fp_smc_jf]
    SMC1 0x70D, smc_jf, 1, jmp far [fp_smc_jf]
    ; 2: the instruction right after the transfer, already in the queue, is the target
    SMC2 0x721, 1
    SMC2 0x722, 2
    SMC2 0x723, 3
    SMC2 0x724, 4
    SMC2 0x725, 5
    SMC2 0x726, 6
    ; 3: the callee (or the JMP target) stores 2 to 46 bytes beyond the return address
    SMC3 0x741, 2, 1
    SMC3 0x742, 14, 1
    SMC3 0x743, 30, 1
    SMC3 0x744, 46, 1
    SMC3 0x745, 14, 2
    SMC3 0x746, 46, 2
    SMC3 0x747, 14, 3
    SMC3 0x748, 46, 3
    SMC3 0x749, 2, 4
    SMC3 0x74A, 30, 4
    SMC3 0x74B, 46, 4
    ; 4: the CALL's own push writes the code that follows
    SMC4 0x761, 2, 1
    SMC4 0x762, 20, 1
    SMC4 0x763, 40, 1
    SMC4 0x764, 2, 2
    SMC4 0x765, 40, 2
    SMC4 0x766, 2, 3
    SMC4 0x767, 40, 3

    ; ---------------------------------------------------------------- 8xx single-step traps
    mov word [tf_n], 0
    mov word [tf_bad], 0
    mov si, h3_t
    mov word [case_id], 0x800
    EMIT 0x800
    pushf
    pop ax
    or ax, 0x0100
    push ax
    popf                            ; TF from the next instruction on: a trap after each one
    nop
h_a: call [p_h1]
h_b: mov bx, h2
h_c: call bx
h_d: jmp [p_h3]
h_e: call far [fp_h4]
h_f: jmp far [fp_h5]
h_g: call dword [p32_h7]
h_h: call far dword [fp32_h8]
h_i: nop
h_end:                              ; the handler clears TF at this trap
    EMIT 0x8FF
    EMIT [tf_n]
    EMIT [tf_bad]
    cmp word [tf_n], TF_N
    jne tf_wrong
    cmp word [tf_bad], 0
    je tf_ok
tf_wrong:
    mov word [case_id], 0x8FF
    call note_bad
tf_ok:

    ; ---------------------------------------------------------------- 9xx INTR sweep
    mov [isw_sp], sp
    mov word [isw_d], 1
    mov word [icount], 0
    mov word [ierr], 0
isw_pre:
    mov word [iflag], 0
    mov ax, [isw_d]
    out SIGDLY_PORT, ax
    mov al, 1
    out SIG_PORT, al                ; INTR after isw_d cycles
    mov bx, ib_t2
    sti
iblk:
ib0: call [p_ia]
ib1: jmp bx
ib2: call far [fp_ic]
ib3: jmp far [fp_id]
ib4: call [p_ia]
ib5: nop
iblk_end:
iwait:
    cmp word [iflag], 0
    je iwait
iwait_end:
    cli
    inc word [isw_d]
    cmp word [isw_d], ISW_N
    jbe isw_pre
    EMIT 0x900
    EMIT [icount]
    EMIT [ierr]
    cmp word [icount], ISW_N
    jne isw_bad
    cmp word [ierr], 0
    je isw_ok
isw_bad:
    mov word [case_id], 0x900
    call note_bad
isw_ok:

    ; ---------------------------------------------------------------- timing (port 80h only)
    TSTART
    mov cx, PERF_N
perf_l:
    call [p_perf_ret]
    mov bx, perf_ret
    call bx
    call far [fp_perf_c]
    jmp [p_perf_j1]
perf_b1:
    mov bx, perf_b2
    jmp bx
perf_b2:
    jmp far [fp_perf_j]
perf_b3:
    loop perf_l
    TSTOP 1

    ; ---------------------------------------------------------------- end
    EMIT 0xFFF
    EMIT [errors]
    EMIT [first_bad]
    mov ax, [errors]
    neg ax                          ; CF = 1 unless AX was 0
    sbb al, al                      ; 00 or FF
    or al, 0x01                     ; 01 or FF
    out STATUS_PORT, al
    hlt
    jmp $

fell_through:                       ; a JMP fell through to the next instruction
    EMIT 0xEEE
    EMIT [case_id]
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

stray_int3:                         ; an INT 3 filler byte was executed
    EMIT 0xEEC
    EMIT [case_id]
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

; ---------------------------------------------------------------- helpers
emit_ax:
    push eax
    movzx eax, ax
    out DATA_PORT, eax
    pop eax
    ret

note_bad:
    inc word [errors]
    cmp word [first_bad], 0
    jne nb_r
    push ax
    mov ax, [case_id]
    mov [first_bad], ax
    pop ax
nb_r:
    ret

report_call:
    push ax
    EMIT [case_id]
    mov ax, [ret_seen]
    sub ax, [exp_ret]
    call emit_ax
    mov ax, [sp_before]
    sub ax, [sp_seen]
    call emit_ax
    EMIT [hit]
    mov ax, [sp_after]
    sub ax, [sp_before]
    call emit_ax
    EMIT [ret_hi]
    mov ax, [ret_seen]
    cmp ax, [exp_ret]
    jne rc_bad
    mov ax, [sp_before]
    sub ax, [sp_seen]
    cmp ax, [exp_delta]
    jne rc_bad
    cmp word [hit], 1
    jne rc_bad
    mov ax, [sp_after]
    cmp ax, [sp_before]
    jne rc_bad
    cmp word [exp_delta], 4
    jne rc_ok
    cmp word [ret_hi], 0
    je rc_ok
rc_bad:
    call note_bad
rc_ok:
    pop ax
    ret

report_jmp:
    push ax
    EMIT [case_id]
    mov ax, [sp_before]
    sub ax, [sp_seen]
    call emit_ax
    EMIT [hit]
    mov ax, [sp_after]
    sub ax, [sp_before]
    call emit_ax
    cmp word [hit], 1
    jne rj_bad
    mov ax, [sp_seen]
    cmp ax, [sp_before]
    jne rj_bad
    mov ax, [sp_after]
    cmp ax, [sp_before]
    je rj_ok
rj_bad:
    call note_bad
rj_ok:
    pop ax
    ret

report_far:
    push ax
    push dx
    EMIT [case_id]
    mov ax, [ret_seen]
    sub ax, [exp_ret]
    call emit_ax
    mov ax, [sp_before]
    sub ax, [sp_seen]
    call emit_ax
    EMIT [hit]
    mov ax, [sp_after]
    sub ax, [sp_before]
    call emit_ax
    mov ax, [cs_seen]
    mov dx, cs
    sub ax, dx
    call emit_ax
    mov ax, [cs_now]
    sub ax, [exp_cs]
    call emit_ax
    EMIT [ret_hi]
    EMIT [cs_hi]                    ; reported only
    mov ax, [ret_seen]
    cmp ax, [exp_ret]
    jne rf_bad
    mov ax, [sp_before]
    sub ax, [sp_seen]
    cmp ax, [exp_delta]
    jne rf_bad
    cmp word [hit], 1
    jne rf_bad
    mov ax, [sp_after]
    cmp ax, [sp_before]
    jne rf_bad
    mov ax, cs
    cmp ax, [cs_seen]
    jne rf_bad
    mov ax, [cs_now]
    cmp ax, [exp_cs]
    jne rf_bad
    cmp word [exp_delta], 8
    jne rf_ok
    cmp word [ret_hi], 0
    je rf_ok
rf_bad:
    call note_bad
rf_ok:
    pop dx
    pop ax
    ret

report_fjmp:
    push ax
    EMIT [case_id]
    mov ax, [sp_before]
    sub ax, [sp_seen]
    call emit_ax
    EMIT [hit]
    mov ax, [cs_now]
    sub ax, [exp_cs]
    call emit_ax
    mov ax, [sp_after]
    sub ax, [sp_before]
    call emit_ax
    cmp word [hit], 1
    jne rfj_bad
    mov ax, [sp_seen]
    cmp ax, [sp_before]
    jne rfj_bad
    mov ax, [cs_now]
    cmp ax, [exp_cs]
    jne rfj_bad
    mov ax, [sp_after]
    cmp ax, [sp_before]
    je rfj_ok
rfj_bad:
    call note_bad
rfj_ok:
    pop ax
    ret

report_ft:                          ; target = the next instruction: run once, bytes pushed, IP
    push ax
    EMIT [case_id]
    EMIT [hit]
    EMIT [ft_delta]
    mov ax, [ret_seen]
    cmp word [exp_delta], 0
    jne rft_call
    mov ax, [exp_ret]               ; a JMP pushes nothing: nothing to compare
rft_call:
    sub ax, [exp_ret]
    call emit_ax
    cmp word [hit], 1
    jne rft_bad
    mov ax, [ft_delta]
    cmp ax, [exp_delta]
    jne rft_bad
    cmp word [exp_delta], 0
    je rft_ok
    mov ax, [ret_seen]
    cmp ax, [exp_ret]
    je rft_ok
rft_bad:
    call note_bad
rft_ok:
    pop ax
    ret

report_ud:
    push ax
    EMIT [case_id]
    EMIT [ud_count]
    mov ax, [ud_ip]
    sub ax, [ud_at]
    call emit_ax
    mov ax, [ud_sp]
    sub ax, [sp_before]
    call emit_ax
    cmp word [ud_count], 1
    jne ru_bad
    mov ax, [ud_ip]
    cmp ax, [ud_at]
    jne ru_bad
    mov ax, [ud_sp]
    cmp ax, [sp_before]
    je ru_ok
ru_bad:
    call note_bad
ru_ok:
    pop ax
    ret

report_gp:
    push ax
    EMIT [case_id]
    EMIT [gp_count]
    mov ax, [gp_ip]
    sub ax, [gp_at]
    call emit_ax
    mov ax, [gp_sp]
    sub ax, [sp_before]
    call emit_ax
    EMIT [gp_nf]
    cmp word [gp_count], 1
    jne rg_bad
    mov ax, [gp_ip]
    cmp ax, [gp_at]
    jne rg_bad
    mov ax, [gp_sp]
    cmp ax, [sp_before]
    jne rg_bad
    cmp word [gp_nf], 0
    je rg_ok
rg_bad:
    call note_bad
rg_ok:
    pop ax
    ret

report_wrap:
    push ax
    EMIT [case_id]
    EMIT [gp_count]
    EMIT [gp_nf]
    EMIT [gp_nw]
    cmp word [gp_count], 0
    jne rw_bad
    cmp word [gp_nf], 1
    jne rw_bad
    cmp word [gp_nw], 0
    je rw_ok
rw_bad:
    call note_bad
rw_ok:
    pop ax
    ret

; ---------------------------------------------------------------- handlers
ud_handler:                         ; INT 6: record, skip the instruction
    push bp
    mov bp, sp
    push ax
    mov ax, [bp + 2]
    mov [ud_ip], ax
    add ax, [ud_len]
    mov [bp + 2], ax
    lea ax, [bp + 8]                ; SP before the fault's frame
    mov [ud_sp], ax
    inc word [ud_count]
    pop ax
    pop bp
    iret

gp_handler:                         ; INT 0Dh: record, resume at [gp_resume]
    push bp
    mov bp, sp
    push ax
    mov ax, [bp + 2]
    mov [gp_ip], ax
    lea ax, [bp + 8]
    mov [gp_sp], ax
    inc word [gp_count]
    mov ax, [gp_resume]
    mov [bp + 2], ax
    pop ax
    pop bp
    iret

gp_nofault:                         ; reached through a pointer read without a fault: a
    inc word [gp_nf]                ; #GP that did not happen (601, 602, 604, 605), or the
    jmp [gp_resume]                 ; wrapped far pointer of 603 / 606
    times 16 - ($ - gp_nofault) db 0x90
gp_nowrap:                          ; = (CS + 1):gp_nofault, reached through the selector a read
    inc word [gp_nw]                ; at seg:10000h (no 16-bit wrap) would find in 603 / 606
    jmp far [gp_rfar]

TF_N equ 19
db_handler:                         ; INT 1 (single-step): send the trapped IP, compare
    push bp
    mov bp, sp
    push ax
    push bx
    mov ax, [bp + 2]
    call emit_ax
    mov bx, [tf_n]
    cmp bx, TF_N
    jae db_bad
    add bx, bx
    cmp ax, [tf_tab + bx]
    je db_cnt
db_bad:
    inc word [tf_bad]
db_cnt:
    inc word [tf_n]
    cmp ax, h_end
    jne db_r
    and word [bp + 6], 0xFEFF       ; clear TF in the saved FLAGS
db_r:
    pop bx
    pop ax
    pop bp
    iret

int_handler:                        ; INTR (vector 20h): the interrupted CS:IP must be a boundary
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push si
    mov ax, cs
    cmp [bp + 4], ax
    jne hx_bad
    mov ax, [bp + 2]                ; interrupted IP
    lea bx, [bp + 8]                ; interrupted SP
    mov si, itab
    mov cx, ITAB_N
hx_find:
    cmp ax, [si]
    je hx_found
    add si, 4
    loop hx_find
    cmp ax, isw_pre                 ; not in the table: only the code around the block
    jb hx_bad
    cmp ax, iwait_end
    ja hx_bad
    cmp ax, iblk
    jb hx_main
    cmp ax, iwait
    jb hx_bad                       ; inside the block but not a boundary
hx_main:
    cmp bx, [isw_sp]
    je hx_done
    jmp hx_bad
hx_found:
    mov cx, [isw_sp]
    sub cx, [si + 2]
    cmp bx, cx
    je hx_done
hx_bad:
    inc word [ierr]
hx_done:
    inc word [icount]
    mov word [iflag], 1
    pop si
    pop cx
    pop bx
    pop ax
    pop bp
    iret

; ---------------------------------------------------------------- targets
callee16:
    mov [sp_seen], sp
    push bp
    mov bp, sp
    push ax
    mov ax, [bp + 2]
    mov [ret_seen], ax
    pop ax
    pop bp
    inc word [hit]
    ret

callee32:                           ; called with a 32-bit operand: a dword was pushed
    mov [sp_seen], sp
    push bp
    mov bp, sp
    push ax
    mov ax, [bp + 2]
    mov [ret_seen], ax
    mov ax, [bp + 4]
    mov [ret_hi], ax
    pop ax
    pop bp
    inc word [hit]
    o32 ret

callee_far:                         ; also run as (CS+1):(callee_far-16): data through DS only
    mov [sp_seen], sp
    push bp
    mov bp, sp
    push ax
    mov ax, [bp + 2]
    mov [ret_seen], ax
    mov ax, [bp + 4]
    mov [cs_seen], ax
    mov ax, cs
    mov [cs_now], ax
    pop ax
    pop bp
    inc word [hit]
    retf

callee_far32:
    mov [sp_seen], sp
    push bp
    mov bp, sp
    push ax
    mov ax, [bp + 2]
    mov [ret_seen], ax
    mov ax, [bp + 4]
    mov [ret_hi], ax
    mov ax, [bp + 6]
    mov [cs_seen], ax
    mov ax, [bp + 8]
    mov [cs_hi], ax
    mov ax, cs
    mov [cs_now], ax
    pop ax
    pop bp
    inc word [hit]
    o32 retf

jt16:
    mov [sp_seen], sp
    inc word [hit]
    jmp [back]

jf_t:                               ; also run as (CS+1):(jf_t-16)
    mov [sp_seen], sp
    push ax
    mov ax, cs
    mov [cs_now], ax
    pop ax
    inc word [hit]
    jmp far [fp_back]

ch1: jmp [p_ch2]
ch2: jmp di                         ; DI = ch3
ch3: jmp dword [p_ch4]
ch4: jmp eax                        ; EAX = ch5
ch5: jmp far [fp_ch5]               ; -> ch6
ch6: jmp [bx]                       ; BX = p_ch7
ch7: jmp word [cs:p_ch8]
ch8: jmp jt16

; single-step targets
h1: ret
h2: ret
h3: jmp si                          ; SI = h3_t
h3_t: jmp h_e
h4: retf
h5: jmp [p_h6]
h6: jmp h_g
h7: o32 ret
h8: o32 retf

; INTR sweep targets: each label is a boundary (itab: IP, SP depth below isw_sp)
ia0: ret
ib_t2: jmp [p_ib2]
ic0: retf
id0: jmp [p_ib4]

perf_ret: ret
perf_retf: retf
perf_j1: jmp [p_perf_b1]
perf_j2: jmp [p_perf_b3]

; self-modifying targets: each starts a 16-byte line, its immediate at offsets 1-2
align 16
smc_c:
    mov ax, 0x0000
    ret
align 16
smc_j:
    mov ax, 0x0000
    jmp [back]
align 16
smc_cf:
    mov ax, 0x0000
    retf
align 16
smc_jf:
    mov ax, 0x0000
    jmp far [fp_back]

g3fn:                               ; store g3_val at [g3_ptr], then return
    push bx
    push dx
    mov bx, [g3_ptr]
    mov dl, [g3_val]
    mov [bx], dl
    pop dx
    pop bx
    nop
    nop
    ret
g3fnf:
    push bx
    push dx
    mov bx, [g3_ptr]
    mov dl, [g3_val]
    mov [bx], dl
    pop dx
    pop bx
    nop
    nop
    retf
g3jn:
    push bx
    push dx
    mov bx, [g3_ptr]
    mov dl, [g3_val]
    mov [bx], dl
    pop dx
    pop bx
    nop
    nop
    jmp [g3_back]
g4fn:
    jmp [g4_dest]

; ---------------------------------------------------------------- data
align 64
ptrs:
p_c16:      dw callee16             ; 00-01 aligned
            db 0
p_c16x:     dw callee16             ; 03-04 across a dword
            times 0x08 - ($ - ptrs) db 0
p_c32:      dd callee32             ; 08-0B
            times 0x0E - ($ - ptrs) db 0
p_c32x:     dd callee32             ; 0E-11 across a dword
            times 0x14 - ($ - ptrs) db 0
p_j16:      dw jt16                 ; 14-15
            times 0x17 - ($ - ptrs) db 0
p_j16x:     dw jt16                 ; 17-18 across a dword
            times 0x20 - ($ - ptrs) db 0
p_j32:      dd jt16                 ; 20-23
            times 0x2F - ($ - ptrs) db 0
p_c16l:     dw callee16             ; 2F-30 across a 16-byte line
            times 0x40 - ($ - ptrs) db 0
fp_c:       dw callee_far, 0        ; 40-43
            times 0x47 - ($ - ptrs) db 0
fp_cx:      dw callee_far, 0        ; 47-4A across a dword
            times 0x4E - ($ - ptrs) db 0
fp_cl:      dw callee_far, 0        ; 4E-51: offset in one 16-byte line, selector in the next
            times 0x54 - ($ - ptrs) db 0
fp_c1:      dw callee_far - 16, 0   ; 54-57
fp_c32:     dd callee_far32         ; 58-5D (m16:32)
            dw 0
            times 0x62 - ($ - ptrs) db 0
fp_c32x:    dd callee_far32         ; 62-67 across a dword
            dw 0
            times 0x70 - ($ - ptrs) db 0
fp_j:       dw jf_t, 0              ; 70-73
            times 0x75 - ($ - ptrs) db 0
fp_jx:      dw jf_t, 0              ; 75-78 across a dword
            times 0x7C - ($ - ptrs) db 0
fp_j1:      dw jf_t - 16, 0         ; 7C-7F
fp_j32:     dd jf_t                 ; 80-85 (m16:32)
            dw 0
fp_back:    dw 0, 0
fp_ch5:     dw ch6, 0
p_ch1:      dw ch1
p_ch2:      dw ch2
p_ch4:      dd ch4
p_ch7:      dw ch7
p_ch8:      dw ch8
ft_p:       dw 0
ft_fp:      dw 0, 0
ft_p32:     dd 0
ft_fp32:    dd 0
            dw 0
p_smc_c:    dw smc_c
p_smc_j:    dw smc_j
fp_smc_cf:  dw smc_cf, 0
fp_smc_jf:  dw smc_jf, 0
g2_p:       dw 0
g2_fp:      dw 0, 0
p_g3fn:     dw g3fn
fp_g3fnf:   dw g3fnf, 0
p_g3jn:     dw g3jn
p_g4fn:     dw g4fn
fp_g4fnf:   dw g4fn, 0
p_h1:       dw h1
p_h3:       dw h3
fp_h4:      dw h4, 0
fp_h5:      dw h5, 0
p_h6:       dw h6
p32_h7:     dd h7
fp32_h8:    dd h8
            dw 0
p_ia:       dw ia0
p_ib2:      dw ib2
p_ib4:      dw ib4
fp_ic:      dw ic0, 0
fp_id:      dw id0, 0
p_perf_ret: dw perf_ret
fp_perf_c:  dw perf_retf, 0
p_perf_j1:  dw perf_j1
p_perf_b1:  dw perf_b1
p_perf_b3:  dw perf_b3
fp_perf_j:  dw perf_j2, 0

; the trapped IPs in order (single-step)
tf_tab:     dw h_a, h1, h_b, h_c, h2, h_d, h3, h3_t, h_e, h4, h_f, h5, h6, h_g, h7
            dw h_h, h8, h_i, h_end
; the boundaries of the INTR block: IP, SP below isw_sp
itab:       dw ib0, 0, ia0, 2, ib1, 0, ib_t2, 0, ib2, 0, ic0, 4, ib3, 0, id0, 0
            dw ib4, 0, ib5, 0, iblk_end, 0
ITAB_N      equ ($ - itab) / 4

align 16
case_id:    dw 0
errors:     dw 0
first_bad:  dw 0
hit:        dw 0
ret_seen:   dw 0
ret_hi:     dw 0
exp_ret:    dw 0
exp_delta:  dw 0
exp_cs:     dw 0
cs_seen:    dw 0
cs_hi:      dw 0
cs_now:     dw 0
cs1:        dw 0
sp_seen:    dw 0
sp_before:  dw 0
sp_after:   dw 0
back:       dw 0
ft_delta:   dw 0
ud_count:   dw 0
ud_len:     dw 0
ud_at:      dw 0
ud_ip:      dw 0
ud_sp:      dw 0
gp_count:   dw 0
gp_nf:      dw 0
gp_nw:      dw 0
gp_rfar:    dw 0, 0
gp_resume:  dw 0
gp_at:      dw 0
gp_ip:      dw 0
gp_sp:      dw 0
cnt16:      dw 0
val16:      dw 0
val32:      dd 0
g3_ptr:     dw 0
g3_val:     dw 0
g3_back:    dw 0
g4_dest:    dw 0
save_sp:    dw 0
tf_n:       dw 0
tf_bad:     dw 0
isw_sp:     dw 0
isw_d:      dw 0
icount:     dw 0
ierr:       dw 0
iflag:      dw 0
t0:         dd 0
