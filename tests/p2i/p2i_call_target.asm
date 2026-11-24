; P2i Lab: the first instruction at the target of a 16-bit CALL, and the first one after a
; RET or a POP, when that instruction takes its address from EIP: JMP rel8 / rel16, Jcc
; taken and not taken, CALL rel, LOOP, JCXZ, Jcc rel16, RET n.
;
; Why: an early redirect of the 16-bit CALL (tried, withdrawn) let the instruction at the
; target issue on the last word of the CALL's microcode, the one that writes EIP; a relative
; branch there computed its target from the old EIP. MS-DOS 6.22 does exactly that during
; its boot (a CALL to a routine that starts with JMP) and hung at "Starting MS-DOS...".
; No test had a function that begins with a jump.
;
; Each path adds its own bit to DX; a wrong jump lands in a field of "inc bx". Three turns
; (the first with cold caches, the others warm). Port E4: DX, then BX.
; Status E0 = 01 when DX = 3 * 7FFh and BX = 0, else FF (computed, not a constant: a wild
; jump to the final OUT does not report success).
BITS 16
org 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
EXPECT      equ 3 * 0x7FF

start:
    cli
    cld
    mov esp, 0x1FF0
    mov bx, cs
    mov ds, bx
    mov ss, bx
    xor bx, bx
    xor dx, dx
    mov cx, 3
again:
    ; ---- the first instruction of the function
    call f1
    call f2
    xor ax, ax
    call f3                      ; ZF set: the Jcc of f3 is taken
    or ax, 1
    call f3                      ; ZF clear: not taken
    call f4
    call f5
    push cx
    mov cx, 2
    call f6
    xor cx, cx
    call f7
    pop cx
    or ax, 1
    call f8
    nop
    call f9
    ; ---- the first instruction after the return
    call rn1
    jmp short kk1                 ; EB at the return address
    times 20 inc bx
kk1: call rn1
    jmp near kk2                  ; E9
    times 20 inc bx
kk2: xor ax, ax
    call rn1
    jz kk3                        ; taken
    times 20 inc bx
kk3: or ax, 1
    call rn1
    jz kk3bad                     ; not taken
    call rn1
    call rn1                      ; E8 at the return address
    push cx
    mov cx, 2
    call rn1
    loop kk4                      ; taken
    times 20 inc bx
kk4: xor cx, cx
    call rn1
    jcxz kk5                      ; taken
    times 20 inc bx
kk5: pop cx
    push ax
    call rn2                      ; RET 2
    jmp short kk6
    times 20 inc bx
    ; ---- the first instruction after a POP
kk6: push dx
    pop dx
    jmp short kk7
    times 20 inc bx
kk7: push dx
    push cx
    pop cx
    pop dx
    jmp near kk8
    times 20 inc bx
kk8: add dx, 0x400
    dec cx
    jnz again

    mov ax, dx
    mov dx, DATA_PORT
    out dx, ax
    xchg ax, bx
    out dx, ax
    ; the status is computed, so that a wild jump to the OUT below does not report success:
    ; AL = 01 only if BX (the paths' sum) = EXPECT and AX (the stray "inc bx") = 0
    xor bx, EXPECT
    or ax, bx
    neg ax                       ; CF = 1 unless AX was 0
    sbb al, al                   ; 00 or FF
    or al, 0x01                  ; 01 or FF
    out STATUS_PORT, al
    hlt
kk3bad:
    inc bx
bad:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

rn1: ret
rn2: ret 2
    times 40 inc bx
f1: jmp short g1                 ; EB first
    times 40 inc bx
g1: add dx, 1
    ret
    times 40 inc bx
f2: jmp near g2                  ; E9 first
    times 200 inc bx
g2: add dx, 2
    ret
    times 40 inc bx
f3: jz g3                        ; 74 first
    add dx, 0x10
    ret
    times 40 inc bx
g3: add dx, 4
    ret
    times 40 inc bx
f4: call g4                      ; E8 first
    add dx, 8
    ret
    times 40 inc bx
g4: add dx, 0x20
    ret
    times 40 inc bx
f5: jmp near g5                  ; E9 first, a long way
    times 40 inc bx
f6: loop g6                      ; E2 first (taken)
    times 40 inc bx
g6: add dx, 0x80
    ret
    times 40 inc bx
f7: jcxz g7                      ; E3 first (taken)
    times 40 inc bx
g7: add dx, 0x100
    ret
    times 40 inc bx
f8: jnz near g8                  ; 0F 85 first (taken)
    times 40 inc bx
g8: add dx, 0x200
    ret
    times 300 inc bx
g5: add dx, 0x40
    ret
    times 40 inc bx
f9: ret 0                        ; C2 first
    times 40 inc bx
times 0x1000 - ($ - $$) db 0
