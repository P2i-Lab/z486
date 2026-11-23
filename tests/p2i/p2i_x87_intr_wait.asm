; P2i Lab: an interrupt taken while an x87 instruction with a memory operand waits for the
; x87, busy with the instruction before it. The 80386 microcode has posted the command, waits
; for the coprocessor with interrupts sampled, abandons the instruction and runs it again
; after the handler. The posted command must not reach the FPU: it would wait for an operand
; that never comes and, with the 486 durations (+pace_rate), hold the CPU for ever.
;
; One interrupt per round, requested DELAY cycles ahead, DELAY = FIRST..LAST: it falls on every
; cycle of the sequence (which lasts about 440 cycles at the 486DX-33 rate), whatever the rate.
; Each round: the result, the x87 stack pointer (an instruction run twice would push twice)
; and the handler count.
; Status port E0: 01 pass, FF fail with the delay of the failing round in the data port E4.

BITS 16
org 0

STATUS_PORT        equ 0xE0
DATA_PORT          equ 0xE4
SIGNAL_PORT        equ 0xE8
SIGNAL_CYCLES_PORT equ 0xEC
SIGNAL_VECTOR_PORT equ 0xF4
INTR_VECTOR        equ 0x20
FIRST              equ 2
LAST               equ 460

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7F0
    xor ax, ax
    mov fs, ax
    mov word [fs:INTR_VECTOR*4], handler
    mov [fs:INTR_VECTOR*4 + 2], cs
    mov al, INTR_VECTOR
    out SIGNAL_VECTOR_PORT, al
    fninit
    sti

    mov si, FIRST               ; the delay of this round
    xor di, di                  ; interrupts expected so far
next:
    mov ax, si
    out SIGNAL_CYCLES_PORT, ax
    mov al, 1
    out SIGNAL_PORT, al
    inc di

    fld dword [f1000]
    fdiv dword [f8]             ; 125; a long instruction: the x87 stays busy
    fild qword [q7]             ; its command waits behind the divide
    faddp st1, st0              ; 132
    fild word [w3]
    fmulp st1, st0              ; 396
    fstp tword [t]
    fld tword [t]
    fild dword [i4]
    fsubp st1, st0              ; 392
    fistp dword [res]
    cmp dword [res], 392
    jne fail
    fnstsw ax
    test ax, 0x3800             ; the stack is empty again
    jnz fail

.wait:                          ; the interrupt of this round
    cmp [count], di
    jb .wait
    jne fail

    inc si
    cmp si, LAST
    jbe next

    mov al, 0x01
    out STATUS_PORT, al
    hlt

fail:
    cli
    mov ax, si
    out DATA_PORT, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

handler:
    inc word [cs:count]
    iret

align 4
count   dw 0
w3      dw 3
res     dd 0
i4      dd 4
f1000   dd 1000.0
f8      dd 8.0
q7      dq 7
t       dt 0.0
