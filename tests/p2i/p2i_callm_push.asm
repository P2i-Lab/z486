; p2i_callm_push.asm - P2i Lab, lot r3 (callm, the review's major point): a CALL whose own push
; lands in the first bytes of its target. Real mode, SS = CS = DS. The target is MOV AX, imm16 /
; RET; SP is set so that the pushed return address overwrites the imm16 (the push writes SP-2 and
; SP-1 = target + 1 and + 2). The MOV then returns either the old imm16 or the return address,
; depending on whether the target bytes were fetched before or after the push. The 386 microcode
; pushes before its PREF, so the target runs the pushed bytes; z486 6d658ed..e647064 runs the new
; bytes in every case here too (measured 2026-11-28), and a 486 is expected to (its CALL's push is
; part of the instruction, before the target is fetched; not documented by Intel). The test
; requires the new bytes for every form, so that a faster CALL [m] keeps that order. The E8 form
; pushes with the CALL rel and reaches the target with a JMP r16, a jump after the store.
; Controls: the push lands two lines after the target's bytes (AX = the old imm16 on every core).
; Forms: CALL [m16] (FF /2, the change), CALL [BX], CALL m16 with the pointer stored just before,
; CALL r16 (FF /2 mod 3), CALL rel16 (E8); target offsets 0..15 in its line.
; E4: per case 1 / 0, then the error count. D0: per case 1 = new bytes, 2 = old bytes, 3 = other.
; Status E0: 01 when every case returned the expected value.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CLASS_PORT  equ 0xD0
OLDV        equ 0x1111
TGT_AREA    equ 0x4000          ; 16 targets per form, each in its own 64-byte block
SAVE_SP     equ 0x7FF0

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0xF000
    mov word [errs], 0
    mov word [form], 0
    jmp near cases

; one case: %1 form (0 CALL [m16], 1 CALL [BX], 2 CALL [m16] stored just before, 3 CALL r16,
; 4 CALL rel16), %2 target offset in its line (0-15), %3 0 = push into the imm16, 1 = control
%macro PCASE 3
    ; the target: MOV AX, OLDV / RET at TGT_AREA + 64 * case + offset
    mov di, TGT_AREA + 64 * (%1 * 32 + %2 * 2 + %3) + %2
    mov byte [di], 0xB8
    mov word [di + 1], OLDV
    mov byte [di + 3], 0xC3
    mov [tptr], di
    mov [save_sp], sp
    mov bx, tptr
    mov dx, di
%if %3 == 0
    lea ax, [di + 3]                 ; the push writes [di + 1], [di + 2]
%else
    lea ax, [di + 3 + 32]            ; the push writes 32 bytes further: another line
%endif
    mov sp, ax
%if %1 == 0
    call [tptr]
%elif %1 == 1
    call [bx]
%elif %1 == 2
    mov [tptr], dx
    call [tptr]
%elif %1 == 3
    call dx
%else
    call near %%rel
    jmp short %%back
%%rel:
    jmp dx                           ; (E8 form: the push happens at the E8, the JMP r16 goes
                                     ; to the target with the return address already stored)
%endif
%%back:
    mov sp, [save_sp]
%if %3 == 1
    mov cx, 4                        ; control: the MOV's bytes are untouched, only the old value
%elif %1 == 4
    mov cx, 2                        ; E8 then JMP r16: a jump after the store, only the new value
%else
    mov cx, 2                        ; the CALL's own push: the new value (as the base core)
%endif
    call classify
%endmacro

cases:
%assign f 0
%rep 5
%assign o 0
%rep 16
    PCASE f, o, 0
    PCASE f, o, 1
%assign o o + 1
%endrep
%assign f f + 1
%endrep
    mov ax, [errs]
    mov dx, DATA_PORT
    out dx, ax
    mov al, 0x01
    cmp word [errs], 0
    je .ok
    mov al, 0xFF
.ok:
    out STATUS_PORT, al
    hlt
    jmp $

; AX = what the target returned, DI = the target, CX = the accepted classes as a mask (bit 1: the
; new bytes, bit 2: the old bytes); the return address the push wrote is the word now at [DI + 1]
; (control cases: [DI + 1] still holds OLDV)
classify:
    push bx
    mov bx, 3
    cmp ax, OLDV
    jne .notold
    mov bx, 2
.notold:
    cmp ax, [di + 1]
    jne .notnew
    cmp word [di + 1], OLDV
    je .notnew
    mov bx, 1
.notnew:
    mov ax, bx
    out CLASS_PORT, ax
    xchg cx, bx                      ; BX = the mask, CL = the class
    shr bx, cl
    and bx, 1                        ; 1 when the class is accepted
    mov ax, bx
    jnz .acc
    inc word [errs]
.acc:
    mov dx, DATA_PORT
    out dx, ax
    pop bx
    ret

align 2
errs:    dw 0
form:    dw 0
tptr:    dw 0
save_sp: dw 0
