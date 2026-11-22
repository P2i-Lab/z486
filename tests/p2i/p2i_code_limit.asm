; P2i Lab: the code-segment limit on the sequential flow, real mode (limit FFFFh).
;   case 1  INC BX at FFFFh runs, then the next instruction would start at 10000h:
;           #GP with IP 0000h pushed (the low word of 10000h), BX incremented
;   case 2  MOV CX, imm16 at FFFEh crosses the limit: #GP with IP FFFEh pushed, CX unchanged
; A 386 or a 486 raises these faults (SingleStepTests 386: F6.2[40], FF.0[98]...); a CPU
; that wraps IP runs the code placed at 10000h, which reports F5.
; Status port E0: 01 pass, F1..F4 wrong frame or register, F5 no fault, FE unexpected #GP.

BITS 16
org 0

STATUS_PORT equ 0xE0

start:
    cli
    mov ax, cs
    mov ds, ax
    mov ss, ax
    mov sp, 0x700
    xor ax, ax
    mov es, ax
    mov word [es:13*4], gp_handler
    mov [es:13*4 + 2], cs
    mov bx, 0x1234
    mov cx, 0x5555
    mov si, 1
    jmp 0xFFFF                  ; case 1

case2:
    mov si, 2
    jmp 0xFFFE

gp_handler:
    mov bp, sp
    mov ax, [bp]                ; pushed IP
    mov dx, [bp + 2]            ; pushed CS
    add sp, 6
    mov di, cs
    cmp dx, di
    jne unexpected
    cmp si, 1
    jne .not1
    cmp ax, 0x0000
    jne fail1
    cmp bx, 0x1235
    jne fail2
    jmp case2
.not1:
    cmp si, 2
    jne unexpected
    cmp ax, 0xFFFE
    jne fail3
    cmp cx, 0x5555
    jne fail4
    mov al, 1
    out STATUS_PORT, al
    hlt

fail1:
    mov al, 0xf1
    jmp report
fail2:
    mov al, 0xf2
    jmp report
fail3:
    mov al, 0xf3
    jmp report
fail4:
    mov al, 0xf4
    jmp report
unexpected:
    mov al, 0xfe
report:
    out STATUS_PORT, al
    hlt

times 0xFFFE - ($ - $$) db 0x90
    db 0xB9                     ; FFFE: MOV CX, imm16 (its last byte is at 10000h)
    db 0x43                     ; FFFF: INC BX (case 1), the low byte of the immediate (case 2)
    mov al, 0xf5                ; 10000: reached only without the fault
    out STATUS_PORT, al
    hlt
