; p2i_callm_real.asm - P2i Lab: CALL r/m and JMP r/m with a memory operand (FF /2, FF /4)
; in real mode (lot r1, change "callm", edit_r1_callm.py, timing study 6 cj-1)
;
; The microcode of CALL [m] and JMP [m] now restarts the prefetch straight from OPR_R (bus code
; PREF_OPR) and CALL [m] forms its stack address in the read's resolve word (the 80386 order):
; CALL [m] 9 -> 7 core cycles, JMP [m] 8 -> 7. This program runs every real-mode form and sends
; what it sees to port E4, so that base7 and the changed core can be compared word for word;
; nothing sent to E4 depends on timing. Cycle counts of the timing loops go to port 80h (not
; compared; the bench's counter is read at port FCh).
;   CALL case (11xh): case number, the return address the callee found at [SP], the bytes
;       pushed (SP before - SP in the callee), the callee's run count (must be 1)
;   JMP case (2xxh): case number, SP before - SP at the target (0), the target's run count (1)
;   line offsets (300h): the sum of the 16 CALL and 16 JMP targets (272) and the stray count (0)
;   b2b (301h): runs of back-to-back CALL [m] / JMP [m] (5)
;   SMC (40xh, 41xh): the value the patched target returned
;   #GP (500h, 501h): fault count, saved IP - the instruction's address (0), SP at the fault -
;       SP before (0: nothing pushed), runs of the no-fault fallback (0)
;   interrupts (600h): interrupts taken, interrupted boundaries that were not valid (0)
;   end (7FFh): error count, first failing case
; Judged here (Intel486 PRM, CALL / JMP: near absolute indirect; "Real-address mode
; exceptions": #GP for an operand beyond the segment limit; self-modifying code needs a jump
; between the store and the modified code, and CALL / JMP are jumps):
;   101 [disp16]            102 [BX] odd address       103 [BX] across a dword
;   104 [BX] across a line  105 [BP+SI+4] (SS)         106 [ES:DI], ES base 16 lower
;   107 [CS:disp16]         108 [EBX+EAX*2] (67)       109 66: 32-bit operand, aligned
;   10A 66: pointer across a dword                     10B pointer stored just before
;   10C pointer stored just before in a cold line      10D cold pointer (read misses)
;   10E [SI] with SI just loaded, cold line            10F the pointer in the push's slot
;   110 SP = 0 (the push wraps to FFFEh)               111 odd SP   112 odd SP across a dword
;   113 66 with SP = 2 mod 4 (push across a dword)     114 nested CALL [m] / JMP [m] to RET
;   115 [GS:disp16], GS base 16 higher
;   201-20D the same forms for JMP [m], 20D a chain of eight JMP [m]
; Status port E0: 01 when the error count is 0 (computed), FFh otherwise or on a fall-through.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
SIG_PORT    equ 0xE8            ; 1: raise INTR after the delay of port ECh
SIGDLY_PORT equ 0xEC            ; INTR delay in cycles (low 16 bits)
TIME_PORT   equ 0x80            ; cycle counts (not compared)
CYCLE_PORT  equ 0xFC            ; the bench's cycle counter
SP0         equ 0xF000
ISW_N       equ 120             ; interrupts in the sweep (delays 1..120 cycles)
PERF_N      equ 200             ; turns of the timing loop

%macro O32CALLM 1               ; 66 FF /2 [disp16]: CALL with a 32-bit operand
    db 0x66, 0xFF, 0x16
    dw %1
%endmacro
%macro O32JMPM 1                ; 66 FF /4 [disp16]: JMP with a 32-bit operand
    db 0x66, 0xFF, 0x26
    dw %1
%endmacro
%macro O32RET 0                 ; 66 C3: RET that pops a 32-bit EIP
    db 0x66, 0xC3
%endmacro

; %1 case number, %2 bytes the CALL pushes, %3 the CALL. The callee records [SP] and SP.
%macro CALLCASE 3+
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

; %1 case number, %2 the JMP. The target records SP and jumps back through [back].
%macro JMPCASE 2+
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

; %1 = 0..5 NOPs between the store into the target's code and the CALL / JMP to it
%macro SMCCASE 1
    xor ax, ax
    mov bx, 0x1100 + %1
    mov [smc_fn + 1], bx            ; the immediate of MOV AX, imm16 at smc_fn
    times %1 nop
    call [p_smc]
    cmp ax, 0x1100 + %1
    je %%c_ok
    mov word [case_id], 0x400 + %1
    call note_bad
%%c_ok:
    out DATA_PORT, ax
    xor ax, ax
    mov bx, 0x2200 + %1
    mov [smj_fn + 1], bx
    mov word [back], %%j_back
    times %1 nop
    jmp [p_smj]
%%j_back:
    cmp ax, 0x2200 + %1
    je %%j_ok
    mov word [case_id], 0x410 + %1
    call note_bad
%%j_ok:
    out DATA_PORT, ax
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
    mov word [fs:0x0D*4], gp_handler
    mov [fs:0x0D*4 + 2], cs
    mov word [fs:0x20*4], int_handler
    mov [fs:0x20*4 + 2], cs
    mov word [errors], 0
    mov word [first_bad], 0

    ; ---------------------------------------------------------------- CALL [m], 16-bit operand
    CALLCASE 0x101, 2, call [p_a]
    mov bx, p_odd
    CALLCASE 0x102, 2, call [bx]
    mov bx, p_x3
    CALLCASE 0x103, 2, call [bx]
    mov bx, p_l15
    CALLCASE 0x104, 2, call [bx]
    mov bp, p_a - 0x10
    mov si, 0x0C
    CALLCASE 0x105, 2, call [bp + si + 4]
    mov ax, cs
    dec ax
    mov es, ax                      ; ES base 16 bytes below CS's
    mov di, p_a + 16
    CALLCASE 0x106, 2, call [es:di]
    mov ax, cs
    mov es, ax
    CALLCASE 0x107, 2, call [cs:p_odd]
    mov ebx, p_x3 - 6
    mov eax, 3
    CALLCASE 0x108, 2, call [ebx + eax*2]
    ; ---------------------------------------------------------------- 32-bit operand (66)
    CALLCASE 0x109, 4, O32CALLM p32_a
    CALLCASE 0x10A, 4, O32CALLM p32_x2
    ; ---------------------------------------------------------------- where the pointer is
    mov word [p_fresh], callee16
    CALLCASE 0x10B, 2, call [p_fresh]
    mov ax, callee16
    mov [p_cold1], ax               ; a line not touched before
    CALLCASE 0x10C, 2, call [p_cold1]
    CALLCASE 0x10D, 2, call [p_cold2]
    mov si, p_cold3
    CALLCASE 0x10E, 2, call [si]
    mov bp, sp
    mov word [bp - 2], callee16     ; the slot the CALL's push writes: read before written
    CALLCASE 0x10F, 2, call [bp - 2]
    ; ---------------------------------------------------------------- where the stack is
    mov [save_sp], sp
    mov ax, cs
    add ax, 0x1000
    mov ss, ax                      ; a stack segment of its own (linear 20000h)
    xor sp, sp                      ; SP = 0: the push wraps to SS:FFFE
    CALLCASE 0x110, 2, call [p_a]
    mov ax, cs
    mov ss, ax
    mov sp, SP0 - 0x101             ; odd SP: the push writes a word at an odd address
    CALLCASE 0x111, 2, call [p_a]
    mov sp, SP0 - 0x103             ; the pushed word crosses a dword
    CALLCASE 0x112, 2, call [p_a]
    mov sp, SP0 - 0x102             ; a 32-bit push across a dword
    CALLCASE 0x113, 4, O32CALLM p32_a
    mov sp, [save_sp]
    ; ---------------------------------------------------------------- nested, other segments
    CALLCASE 0x114, 2, call [p_nest1]
    mov ax, cs
    inc ax
    mov gs, ax                      ; GS base 16 bytes above CS's
    CALLCASE 0x115, 2, call [gs:p_a - 16]
    mov word [b2b], 0
    call [p_cnt]
    call [p_cnt]
    call [p_cnt]
    call [p_cnt]
    jmp [p_cntj]
b2b_back:
    mov ax, 0x301
    out DATA_PORT, ax
    mov ax, [b2b]
    out DATA_PORT, ax
    cmp ax, 5
    je b2b_ok
    mov word [case_id], 0x301
    call note_bad
b2b_ok:

    ; ---------------------------------------------------------------- JMP [m]
    JMPCASE 0x201, jmp [pj_a]
    mov bx, pj_odd
    JMPCASE 0x202, jmp [bx]
    mov bx, pj_x3
    JMPCASE 0x203, jmp [bx]
    mov bx, pj_l15
    JMPCASE 0x204, jmp [bx]
    mov bp, pj_a - 0x10
    mov si, 0x0C
    JMPCASE 0x205, jmp [bp + si + 4]
    mov ax, cs
    dec ax
    mov es, ax
    mov di, pj_a + 16
    JMPCASE 0x206, jmp [es:di]
    mov ax, cs
    mov es, ax
    JMPCASE 0x207, jmp [cs:pj_odd]
    mov ebx, pj_x3 - 6
    mov eax, 3
    JMPCASE 0x208, jmp [ebx + eax*2]
    JMPCASE 0x209, O32JMPM pj32_a
    JMPCASE 0x20A, O32JMPM pj32_x2
    mov word [pj_fresh], jt16
    JMPCASE 0x20B, jmp [pj_fresh]
    JMPCASE 0x20C, jmp [pj_cold2]
    JMPCASE 0x20D, jmp [p_ch1]

    ; ---------------------------------------------------------------- targets at 16 line offsets
    xor dx, dx
    xor bx, bx                      ; "inc bx" fills the bytes around the targets
    mov si, tl_ptrs
    mov cx, 16
tl_loop:
    call [si]
    add si, 2
    loop tl_loop
    mov word [back], tj_back
    mov si, tj_ptrs
    mov cx, 16
tj_loop:
    jmp [si]
tj_back:
    add si, 2
    loop tj_loop
    mov ax, 0x300
    out DATA_PORT, ax
    mov ax, dx
    out DATA_PORT, ax
    mov ax, bx
    out DATA_PORT, ax
    cmp dx, 2 * 136
    jne tl_bad
    cmp bx, 0
    je tl_ok
tl_bad:
    mov word [case_id], 0x300
    call note_bad
tl_ok:

    ; ---------------------------------------------------------------- self-modifying targets
    SMCCASE 0
    SMCCASE 1
    SMCCASE 2
    SMCCASE 3
    SMCCASE 4
    SMCCASE 5
    ; the target is the instruction right after the CALL / JMP, already in the prefetch queue
    mov byte [smn_i + 1], 0x77
    call [p_smn]
smn_i:
    mov al, 0x00                    ; B0 ib: the immediate was just patched to 77h
    add sp, 2                       ; the return address (smn_i)
    out DATA_PORT, al
    cmp al, 0x77
    je smn_ok
    mov word [case_id], 0x420
    call note_bad
smn_ok:
    mov byte [smjn_i + 1], 0x66
    jmp [p_smjn]
smjn_i:
    mov al, 0x00
    out DATA_PORT, al
    cmp al, 0x66
    je smjn_ok
    mov word [case_id], 0x421
    call note_bad
smjn_ok:

    ; ---------------------------------------------------------------- #GP: pointer at offset FFFFh
    mov ax, cs
    add ax, 0x2000
    mov es, ax                      ; ES base 30000h; ES:FFFF and the next byte (40000h) hold
    mov ax, gp_nofault              ; gp_nofault, run only if the read did not fault
    mov [es:0xFFFF], al
    mov bx, es
    add bx, 0x1000
    mov fs, bx
    mov [fs:0], ah
    mov word [case_id], 0x500
    mov word [gp_count], 0
    mov word [gp_nf], 0
    mov word [gp_resume], gp1_after
    mov word [gp_at], gp1_at
    mov [sp_before], sp
gp1_at:
    call [es:0xFFFF]                ; a word across the limit: #GP before anything is pushed
gp1_after:
    call report_gp
    mov word [case_id], 0x501
    mov word [gp_count], 0
    mov word [gp_nf], 0
    mov word [gp_resume], gp2_after
    mov word [gp_at], gp2_at
    mov [sp_before], sp
gp2_at:
    jmp [es:0xFFFF]
gp2_after:
    call report_gp
    mov ax, cs
    mov es, ax

    ; ---------------------------------------------------------------- interrupts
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
    sti
iblk:
ib0: call [p_ia]
ib1: jmp [p_ibt]
ib2: O32CALLM p32_if
ib3: call [p_ic]
ib4: jmp [p_idt]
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
    mov ax, 0x600
    out DATA_PORT, ax
    mov ax, [icount]
    out DATA_PORT, ax
    mov ax, [ierr]
    out DATA_PORT, ax
    cmp word [icount], ISW_N
    jne isw_bad
    cmp word [ierr], 0
    je isw_ok
isw_bad:
    mov word [case_id], 0x600
    call note_bad
isw_ok:

    ; ---------------------------------------------------------------- timing (not compared)
    in eax, CYCLE_PORT
    mov [t0], eax
    mov cx, PERF_N
perf_l:
    call [p_ret]
    call [p_ret]
    call [p_ret]
    call [p_ret]
    jmp [p_pj1]
perf_back:
    loop perf_l
    in eax, CYCLE_PORT
    sub eax, [t0]
    out TIME_PORT, eax              ; PERF_N x (4 CALL [m] + 4 RET + 4 JMP [m] + LOOP)

    ; ---------------------------------------------------------------- end
    mov ax, 0x7FF
    out DATA_PORT, ax
    mov ax, [errors]
    out DATA_PORT, ax
    mov ax, [first_bad]
    out DATA_PORT, ax
    mov ax, [errors]
    neg ax                          ; CF = 1 unless AX was 0
    sbb al, al                      ; 00 or FF
    or al, 0x01                     ; 01 or FF
    out STATUS_PORT, al
    hlt
    jmp $

fell_through:                       ; a JMP [m] fell through to the next instruction
    mov ax, [case_id]
    out DATA_PORT, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

; ---------------------------------------------------------------- targets and reports
callee16:
    mov [sp_seen], sp
    push bp
    mov bp, sp
    mov ax, [bp + 2]
    mov [ret_seen], ax
    pop bp
    inc word [hit]
    ret

callee32:                           ; called with a 32-bit operand: a dword was pushed
    mov [sp_seen], sp
    push bp
    mov bp, sp
    mov ax, [bp + 2]
    mov [ret_seen], ax
    mov ax, [bp + 4]
    mov [ret_hi], ax
    pop bp
    inc word [hit]
    O32RET

jt16:
    mov [sp_seen], sp
    inc word [hit]
    jmp [back]

nest1:
    mov [sp_seen], sp
    push bp
    mov bp, sp
    mov ax, [bp + 2]
    mov [ret_seen], ax
    pop bp
    inc word [hit]
    call [p_nest2]
    call [p_retonly]
    call [p_retonly]
    jmp [p_retonly]                 ; a JMP [m] to a RET: returns from nest1
nest2:
    call [p_nest3]
    ret
nest3:
    jmp [p_retonly]                 ; returns to nest2
retonly:
    ret

cnt_fn:
    inc word [b2b]
    ret
cntj_fn:
    inc word [b2b]
    jmp [p_b2b_back]

ch1: jmp [p_ch2]
ch2: jmp [p_ch3]
ch3: jmp [p_ch4]
ch4: jmp [p_ch5]
ch5: jmp [p_ch6]
ch6: jmp [p_ch7]
ch7: jmp [p_ch8]
ch8: jmp [p_jt16]

report_call:
    push ax
    mov ax, [case_id]
    out DATA_PORT, ax
    mov ax, [ret_seen]
    out DATA_PORT, ax
    mov ax, [sp_before]
    sub ax, [sp_seen]
    out DATA_PORT, ax
    mov ax, [hit]
    out DATA_PORT, ax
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
    cmp word [ret_hi], 0            ; a 32-bit push: the high word of EIP is 0
    je rc_ok
rc_bad:
    call note_bad
rc_ok:
    pop ax
    ret

report_jmp:
    push ax
    mov ax, [case_id]
    out DATA_PORT, ax
    mov ax, [sp_before]
    sub ax, [sp_seen]
    out DATA_PORT, ax
    mov ax, [hit]
    out DATA_PORT, ax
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

report_gp:                          ; after a #GP case: count 1, IP of the CALL / JMP, nothing pushed
    push ax
    mov ax, [case_id]
    out DATA_PORT, ax
    mov ax, [gp_count]
    out DATA_PORT, ax
    mov ax, [gp_ip]
    sub ax, [gp_at]
    out DATA_PORT, ax
    mov ax, [gp_sp]
    sub ax, [sp_before]
    out DATA_PORT, ax
    mov ax, [gp_nf]
    out DATA_PORT, ax
    cmp word [gp_count], 1
    jne rg_bad
    mov ax, [gp_ip]
    cmp ax, [gp_at]
    jne rg_bad
    mov ax, [gp_sp]
    cmp ax, [sp_before]
    jne rg_bad
    cmp word [gp_nf], 0
    jne rg_bad
    mov ax, sp
    add ax, 4                       ; this routine's return address and AX
    cmp ax, [sp_before]
    je rg_ok
rg_bad:
    call note_bad
rg_ok:
    pop ax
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

gp_handler:                         ; real-mode #GP (INT 0Dh): record, resume at [gp_resume]
    push bp
    mov bp, sp
    push ax
    mov ax, [bp + 2]
    mov [gp_ip], ax
    lea ax, [bp + 8]                ; SP before the fault's frame
    mov [gp_sp], ax
    inc word [gp_count]
    mov ax, [gp_resume]
    mov [bp + 2], ax
    pop ax
    pop bp
    iret

gp_nofault:                         ; reached only if the read at FFFFh did not fault
    inc word [gp_nf]
    mov sp, [sp_before]
    jmp [gp_resume]

; the interrupt sweep's block: each label below is an instruction boundary, with SP = the
; sweep's SP minus its depth (itab)
ia0: call [p_ig]
ia1: ret
ig0: jmp [p_ih]
ih0: ret
ibt0: jmp [p_ib2]
if0: O32RET
ic0: ret
idt0: jmp [p_ib5]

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
    cmp ax, iblk_end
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

; self-modifying targets
smc_fn:
    mov ax, 0x0000                  ; B8 iw: patched before each call
    ret
smj_fn:
    mov ax, 0x0000
    jmp [back]

pj1: jmp [p_pj2]
pj2: jmp [p_pj3]
pj3: jmp [p_pjb]

; ---------------------------------------------------------------- targets at the 16 offsets
align 32
tl_area:
%assign k 0
%rep 16
    times (tl_area - $$) + 32*k + k - ($ - $$) db 0x43
tl_f%+k:
    add dx, k + 1
    ret
%assign k k + 1
%endrep
    times (tl_area - $$) + 32*16 - ($ - $$) db 0x43
tj_area:
%assign k 0
%rep 16
    times (tj_area - $$) + 32*k + k - ($ - $$) db 0x43
tj_f%+k:
    add dx, k + 1
    jmp [back]
%assign k k + 1
%endrep
    times (tj_area - $$) + 32*16 - ($ - $$) db 0x43

; ---------------------------------------------------------------- data
align 64
%macro PUTW 2                       ; a word at offset %1 of ptrs
    times (ptrs - $$) + %1 - ($ - $$) db 0
    dw %2
%endmacro
%macro PUTD 2
    times (ptrs - $$) + %1 - ($ - $$) db 0
    dd %2
%endmacro
ptrs:
    PUTW 0x00, callee16             ; p_a     aligned
    PUTW 0x05, callee16             ; p_odd   odd
    PUTW 0x0B, callee16             ; p_x3    across a dword
    PUTW 0x1F, callee16             ; p_l15   across a dword and a 16-byte line
    PUTD 0x24, callee32             ; p32_a
    PUTD 0x2A, callee32             ; p32_x2  across a dword
    PUTW 0x40, jt16
    PUTW 0x45, jt16
    PUTW 0x4B, jt16
    PUTW 0x5F, jt16
    PUTD 0x64, jt16
    PUTD 0x6A, jt16
    times (ptrs - $$) + 0x80 - ($ - $$) db 0
p_a     equ ptrs + 0x00
p_odd   equ ptrs + 0x05
p_x3    equ ptrs + 0x0B
p_l15   equ ptrs + 0x1F
p32_a   equ ptrs + 0x24
p32_x2  equ ptrs + 0x2A
pj_a    equ ptrs + 0x40
pj_odd  equ ptrs + 0x45
pj_x3   equ ptrs + 0x4B
pj_l15  equ ptrs + 0x5F
pj32_a  equ ptrs + 0x64
pj32_x2 equ ptrs + 0x6A

align 16
p_fresh:     dw 0
pj_fresh:    dw 0
p_nest1:     dw nest1
p_nest2:     dw nest2
p_nest3:     dw nest3
p_retonly:   dw retonly
p_ret:       dw retonly
p_cnt:       dw cnt_fn
p_cntj:      dw cntj_fn
p_b2b_back:  dw b2b_back
p_ch1:       dw ch1
p_ch2:       dw ch2
p_ch3:       dw ch3
p_ch4:       dw ch4
p_ch5:       dw ch5
p_ch6:       dw ch6
p_ch7:       dw ch7
p_ch8:       dw ch8
p_jt16:      dw jt16
p_smc:       dw smc_fn
p_smj:       dw smj_fn
p_smn:       dw smn_i
p_smjn:      dw smjn_i
p_ia:        dw ia0
p_ig:        dw ig0
p_ih:        dw ih0
p_ibt:       dw ibt0
p_ib2:       dw ib2
p_ic:        dw ic0
p_idt:       dw idt0
p_ib5:       dw ib5
p_pj1:       dw pj1
p_pj2:       dw pj2
p_pj3:       dw pj3
p_pjb:       dw perf_back
align 4
p32_if:      dd if0

align 16
itab:                               ; boundary, depth below the sweep's SP
    dw ib0, 0, ib1, 0, ib2, 0, ib3, 0, ib4, 0, ib5, 0
    dw ia0, 2, ia1, 2, ig0, 4, ih0, 4, ibt0, 0, if0, 4, ic0, 2, idt0, 0
ITAB_N equ ($ - itab) / 4

tl_ptrs:
%assign k 0
%rep 16
    dw tl_f%+k
%assign k k + 1
%endrep
tj_ptrs:
%assign k 0
%rep 16
    dw tj_f%+k
%assign k k + 1
%endrep

align 16
case_id:    dw 0
exp_delta:  dw 0
exp_ret:    dw 0
ret_seen:   dw 0
ret_hi:     dw 0
sp_seen:    dw 0
sp_before:  dw 0
sp_after:   dw 0
hit:        dw 0
back:       dw 0
errors:     dw 0
first_bad:  dw 0
save_sp:    dw 0
b2b:        dw 0
gp_count:   dw 0
gp_ip:      dw 0
gp_sp:      dw 0
gp_nf:      dw 0
gp_resume:  dw 0
gp_at:      dw 0
iflag:      dw 0
icount:     dw 0
ierr:       dw 0
isw_d:      dw 0
isw_sp:     dw 0
align 4
t0:         dd 0

; cold pointers: each in a 64-byte block of its own, never touched before its case
align 64
p_cold1:    dw 0
    times 62 db 0
p_cold2:    dw callee16
    times 62 db 0
p_cold3:    dw callee16
    times 62 db 0
pj_cold2:   dw jt16
    times 62 db 0
