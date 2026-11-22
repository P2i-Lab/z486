; P2i Lab: the direct m64 x87 store (DD /2 FST m64, DD /3 FSTP m64), 16-bit real-mode code.
;   1-4  FSTP m64 of 1234.0 at four alignments: the 8 bytes written, the bytes around untouched
;   5    FST m64: the value stays on the stack
;   6    FSTP m64 pops
;   7    FSTP m64 at offset FFFAh: #GP (the high double word crosses the segment limit), nothing
;        written, nothing popped
; Then 32 x FSTP m64 for the pacer statistics.
; Status port E0: 01 pass, FF fail with the case number in the data port E4.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

%macro STCHK 2              ; buffer offset (the 8 bytes start at buf + offset), case
    mov di, buf
    mov cx, 12
    mov ax, 0x5A5A
    rep stosw
    fld qword [val]
    fstp qword [buf + %1]
    mov bx, %2
    cmp word [buf + %1], 0x0000
    jne fail
    cmp word [buf + %1 + 2], 0x0000
    jne fail
    cmp word [buf + %1 + 4], 0x4800
    jne fail
    cmp word [buf + %1 + 6], 0x4093
    jne fail
    cmp byte [buf + %1 - 1], 0x5A
    jne fail
    cmp byte [buf + %1 + 8], 0x5A
    jne fail
%endmacro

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
    mov word [fs:13*4], gp_handler
    mov [fs:13*4 + 2], cs
    fninit

    STCHK 4, 1
    STCHK 5, 2
    STCHK 6, 3
    STCHK 7, 4

    ; 5: FST m64 keeps the value
    fld qword [val]
    fst qword [buf + 4]
    fistp word [res]
    mov bx, 5
    cmp word [res], 1234
    jne fail
    cmp word [buf + 10], 0x4093
    jne fail

    ; 6: FSTP m64 pops: the stack is empty again
    fld qword [val]
    fstp qword [buf + 4]
    fnstsw ax
    mov bx, 6
    and ax, 0x3800
    jnz fail

    ; 7: the limit
    fld1
    mov byte [gp_seen], 0
    mov si, 0xFFFA
    fstp qword [si]             ; DD 1C: two bytes, skipped by the handler
    mov bx, 7
    cmp byte [gp_seen], 1
    jne fail
    fnstsw ax
    shr ax, 11
    and ax, 7
    cmp ax, 7
    jne fail
    fstp st0

    fld1
    mov cx, 32
l1: fst qword [buf + 4]
    fwait
    loop l1

    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

gp_handler:
    push bp
    mov bp, sp
    add word [bp + 2], 2
    pop bp
    mov byte [cs:gp_seen], 1
    iret

fail:
    mov ax, bx
    mov dx, DATA_PORT
    out dx, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

align 8
val     dq 1234.0
res     dw 0
gp_seen db 0
align 8
buf     times 24 db 0
