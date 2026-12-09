; p2i_cwunm.asm (P2i Lab, 2026-12-09, characterisation): FLDCW unmasks an exception whose flag is already set.
; Intel (FLDCW): the exception is raised on the next waiting x87 instruction. Each case sets ZE (masked) with
; FDIV by zero, then loads a control word with ZM clear, then runs one instruction; port E4 gets, per case, the
; fault count right after that instruction (low byte) and after a following FWAIT (high byte). Expected on a
; 486: 0101h for every case (fault at the instruction), except 10 (0000h: nothing pending) and 6 (FNSTSW's AX).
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
    mov sp, 0x700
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
%macro SETZE 0
    fninit
    fldz
    fld1
    fdiv st0, st1                            ; ZE masked: the flag only
    mov byte [fault_seen], 0
%endmacro
%macro REC 0
    mov al, [fault_seen]
    fwait
    mov ah, [fault_seen]
    out OUT_PORT, ax
    fninit
%endmacro
    ; 1: FLDCW, then FLD m32 at once
    SETZE
    fldcw word [unmask_ze]
    fld dword [real_2_0]
    REC
    ; 2: FLDCW, then FWAIT
    SETZE
    fldcw word [unmask_ze]
    fwait
    REC
    ; 3: FSQRT, FLDCW (queued behind it), FLD m32
    SETZE
    fld dword [real_2_0]
    fsqrt
    fldcw word [unmask_ze]
    fld dword [real_2_0]
    REC
    ; 4: FSQRT, FLDCW, FWAIT
    SETZE
    fld dword [real_2_0]
    fsqrt
    fldcw word [unmask_ze]
    fwait
    REC
    ; 5: FSQRT, FLDCW, six NOPs, FLD m32
    SETZE
    fld dword [real_2_0]
    fsqrt
    fldcw word [unmask_ze]
    nop
    nop
    nop
    nop
    nop
    nop
    fld dword [real_2_0]
    REC
    ; 6: FLDCW, then FNSTSW AX (no wait): the status word (ES bit 7, B bit 15)
    SETZE
    fldcw word [unmask_ze]
    fnstsw ax
    out OUT_PORT, ax
    fninit
    ; 7: FSQRT, FLDCW, FLD ST(0)
    SETZE
    fld dword [real_2_0]
    fsqrt
    fldcw word [unmask_ze]
    fld st0
    REC
    ; 8: FSQRT, FLDCW, FADD m32
    SETZE
    fld dword [real_2_0]
    fsqrt
    fldcw word [unmask_ze]
    fadd dword [real_2_0]
    REC
    ; 9: FLDCW, then FADD m32 at once
    SETZE
    fldcw word [unmask_ze]
    fadd dword [real_2_0]
    REC
    ; 10: no flag set: FLDCW, FLD m32 (no fault)
    fninit
    fld1
    mov byte [fault_seen], 0
    fldcw word [unmask_ze]
    fld dword [real_2_0]
    REC
    ; 11: FSQRT, FLDCW, FLD m32, the FLDCW's control word read back with FNSTCW right after
    SETZE
    fld dword [real_2_0]
    fsqrt
    fldcw word [unmask_ze]
    fnstcw word [cw_back]
    mov ax, [cw_back]
    out OUT_PORT, ax
    fninit
    mov al, 0x01
    mov dx, STATUS_PORT
    out dx, al
    hlt
    jmp $
fpu_fault:
    inc byte [cs:fault_seen]
    fnclex
    iret
align 4
real_2_0:   dd 0x40000000
unmask_ze:  dw 0x037b
cw_back:    dw 0
fault_seen: db 0
