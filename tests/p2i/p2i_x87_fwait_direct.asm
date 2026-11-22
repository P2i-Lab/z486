; P2i Lab: FWAIT after an x87 instruction taken by the direct m32 path waits for it.
; With the zero-divide exception unmasked and CR0.NE set, FDIV m32 by zero is stopped and the
; FWAIT that follows must report it (interrupt 16, return address = the FWAIT). If FWAIT did
; not wait for the x87 (BUSY# seen inactive while the direct command was queued or took its
; operand), the exception would come later, at the next x87 instruction.
;   1  the handler ran before the instruction after FWAIT
;   2  its return address is the FWAIT
;   3  the operand is unchanged (the instruction was stopped)
;   4-5 the same with FIDIV m16 (the 80386 route), for comparison
; Status port E0: 01 pass, FF fail with the case number in the data port E4.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov ss, ax
    mov sp, 0x7F0
    xor ax, ax
    mov es, ax
    mov word [es:16*4], mf_handler
    mov [es:16*4 + 2], cs

    fninit
    fldcw [cw_ze]
    fld1
    mov byte [seen], 0
    fdiv dword [zero]           ; direct m32 path
w1: fwait
    mov bx, 1
    cmp byte [seen], 1
    jne fail
    mov bx, 2
    cmp word [ret_ip], w1
    jne fail
    fstp dword [dst]
    mov bx, 3
    cmp word [dst + 2], 0x3F80
    jne fail
    cmp word [dst], 0
    jne fail

    fld1
    mov byte [seen], 0
    fidiv word [zero]           ; 80386 route
w2: fwait
    mov bx, 4
    cmp byte [seen], 1
    jne fail
    mov bx, 5
    cmp word [ret_ip], w2
    jne fail

    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

mf_handler:
    push bp
    mov bp, sp
    push ax
    mov ax, [bp + 2]
    mov [cs:ret_ip], ax
    mov byte [cs:seen], 1
    fnclex
    pop ax
    pop bp
    iret

fail:
    mov ax, bx
    mov dx, DATA_PORT
    out dx, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

align 4
zero    dd 0
dst     dd 0
cw_ze   dw 0x037B
ret_ip  dw 0
seen    db 0
