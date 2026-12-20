; p2i_x87_dlirq.asm - P2i Lab (dl, the Fast core): an interrupt at each clock of a run of x87 instructions with an m32 operand (in the cache,
; across two double words, in a line that the cache does not hold), register forms, stores and a divide between them. The handler keeps the
; x87 state with FNSAVE and gives it back with FRSTOR, after using the x87 itself; it also notes the pointers that it finds.
; One interrupt a round, DELAY = FIRST..LAST cycles ahead. The result of every round must be that of the round without an interrupt.
; Status E0: 01, or FFh with the delay on port E4.
BITS 16
org 0
STATUS_PORT        equ 0xE0
DATA_PORT          equ 0xE4
SIGNAL_PORT        equ 0xE8
SIGNAL_CYCLES_PORT equ 0xEC
SIGNAL_VECTOR_PORT equ 0xF4
INTR_VECTOR        equ 0x20
FIRST              equ 1
LAST               equ 330
start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x2FF0
    xor ax, ax
    mov fs, ax
    mov word [fs:INTR_VECTOR*4], handler
    mov [fs:INTR_VECTOR*4 + 2], cs
    mov al, INTR_VECTOR
    out SIGNAL_VECTOR_PORT, al
    fninit
    mov word [coldp], cold
    call round                          ; without an interrupt: the result to find
    mov eax, [r1]
    mov [w1], eax
    mov eax, [r2]
    mov [w1 + 4], eax
    mov eax, [r2 + 4]
    mov [w1 + 8], eax
    mov eax, [r3]
    mov [w1 + 12], eax
    out DATA_PORT, eax
    mov eax, [r1]
    out DATA_PORT, eax
    mov eax, [r2]
    out DATA_PORT, eax
    mov eax, [r2 + 4]
    out DATA_PORT, eax
    sti
    mov si, FIRST
next:
    mov dword [r1], 0
    mov dword [r2], 0
    mov dword [r2 + 4], 0
    mov dword [r3], 0
    mov word [coldp], cold
    mov dword [fs:0x4000], 0            ; (time for the queue to empty)
    mov ax, si
    out SIGNAL_CYCLES_PORT, ax
    mov al, 1
    out SIGNAL_PORT, al
    inc word [expect]
    call round
    mov eax, [r1]
    cmp eax, [w1]
    jne fail
    mov eax, [r2]
    cmp eax, [w1 + 4]
    jne fail
    mov eax, [r2 + 4]
    cmp eax, [w1 + 8]
    jne fail
    mov eax, [r3]
    cmp eax, [w1 + 12]
    jne fail
    fnstsw ax
    test ax, 0x3800
    jnz fail
    mov di, [expect]
    mov cx, 4000
.wait:
    cmp [count], di
    je .ok
    dec cx
    jnz .wait
    jmp fail
.ok:
    inc si
    cmp si, LAST
    jbe next
    mov eax, [hsum]
    out DATA_PORT, eax                  ; (depends on where the interrupts fall: not to be compared)
    mov al, 0x01
    out STATUS_PORT, al
    hlt
fail:
    cli
    movzx eax, si
    out DATA_PORT, eax
    mov eax, [r1]
    out DATA_PORT, eax
    mov eax, [r2]
    out DATA_PORT, eax
    mov eax, [r3]
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

round:
    mov di, [coldp]
    mov bx, vals
    fld dword [bx]
    fmul dword [bx + 4]
    fld dword [bx + 8]
    fmul dword [bx + 12]
    fxch st1
    fld dword [bx + 2]                  ; across two double words
    fadd dword [bx + 20]
    fxch st2
    faddp st1, st0
    fild dword [bx + 24]
    fmulp st1, st0
    fadd dword [di]                     ; a line that the cache does not hold
    fxch st1
    fdiv dword [bx + 16]
    fld dword [bx]
    fadd dword [bx + 4]
    fxch st1
    fsub dword [bx + 8]
    fxch st1
    fld dword [bx + 12]
    fstp dword [r3]
    fld dword [r3]
    faddp st1, st0
    mov eax, [bx]
    fmul dword [bx + 28]
    add eax, [bx + 4]
    fild dword [bx + 24]
    fidiv dword [bx + 32]
    faddp st1, st0
    faddp st1, st0
    fst dword [r1]
    faddp st1, st0
    fxch st0
    fstp qword [r2]
    ret

handler:
    push eax
    push bx
    inc word [cs:count]
    fnsave [cs:save]
    mov eax, [cs:save + 6]              ; FIP, FOP, FDP
    rol dword [cs:hsum], 7
    add [cs:hsum], eax
    mov eax, [cs:save + 10]
    add [cs:hsum], eax
    mov bx, vals
    fld dword [cs:bx + 4]
    fmul dword [cs:bx + 12]
    fstp dword [cs:save + 100]
    frstor [cs:save]
    pop bx
    pop eax
    iret

align 4
count:  dw 0
expect: dw 0
hsum:   dd 0
coldp:  dw 0
        dw 0
r1:     dd 0
r2:     dq 0
r3:     dd 0
w1:     dd 0, 0, 0, 0
align 16
vals:   dd 1.5, 2.25, -3.0, 0.1, 7.0, 1000.0, 12345, 0.333, 17
align 16
save:   times 120 db 0
align 16
cold:   dd 3.75
