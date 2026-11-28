; p2i_dlim_rm.asm - P2i Lab: data reads that run past the 64 KB segment limit in real mode.
; A 386 / 486 raises interrupt 13 when any byte of a data operand lies past offset FFFFh
; (SingleStepTests 80386 real-mode data: in 03.MOO, 3B.MOO, 01.MOO, 2B.MOO, 33.MOO, 23.MOO,
; 0B.MOO, 13.MOO and 1B.MOO every word operand at DS:FFFFh raises it, with the instruction's IP
; pushed). For an SS-based operand the expected vector is 12, the stack segment's fault (as for
; POP at SP = FFFFh in the same data; the data has no SS-based read of this kind). The cases are
; reads that z486 runs on its direct load path (MOV r, m; ALU r, m; MOVZX): alone, right after a
; direct load that fits, and right before one; a byte at FFFFh and a word at FFFEh fit.
; Per case (port E4): the case number, the vector taken (0 none, 12, 13), the pushed IP (0 when
; none), the low word of the destination register after the case (7777h = unchanged), the low
; word of the second register (BX, or CX in cases 9 and 12), then the four expected values. A
; mismatch counts; status E0: 01 when every case matches, FFh otherwise.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
SEGD        equ 0x3000          ; the data segment of the cases
SEGS        equ 0x4000          ; the stack segment of cases 6 and 12

; CASE_BEGIN n, expected vector, the label of the instruction expected to fault (0: none),
; expected first register, expected second register; then the case's instructions, CASE_END n
%macro CASE_BEGIN 5
    mov word [cno], %1
    mov word [vec], 0
    mov word [fip], 0
    mov word [resume], case_end_%1
    mov word [e_vec], %2
    mov word [e_ip], %3
    mov word [e_r1], %4
    mov word [e_r2], %5
    mov eax, 0x77777777
    mov ebx, 0x77777777
    mov ecx, 0x77777777
    mov dx, SEGD
    mov ds, dx
    mov si, 0xFFFF
    mov di, 0xFFFC
    mov bp, 0xFFFF
    nop
    nop
%endmacro
%macro CASE_END 1
case_end_%1:
    mov dx, cs
    mov ds, dx
    mov ss, dx
    mov sp, 0x7F00
    mov [r1], ax
    mov [r2], bx
%if %1 == 9 || %1 == 12
    mov [r2], cx
%endif
    call report
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov ss, ax
    mov sp, 0x7F00
    xor ax, ax
    mov es, ax
    mov word [es:12 * 4], int12
    mov [es:12 * 4 + 2], cs
    mov word [es:13 * 4], int13
    mov [es:13 * 4 + 2], cs
    mov word [errs], 0
    ; the bytes at the segment ends, and the first ones of the next 64 KB (a read that did not
    ; fault would take them)
    mov ax, SEGD
    mov es, ax
    mov dword [es:0xFFFC], 0x44332211
    mov ax, SEGD + 0x1000
    mov es, ax
    mov dword [es:0x0000], 0x88776655
    mov ax, SEGS
    mov es, ax
    mov word [es:0xFFFE], 0x9A9A
    mov byte [es:0xFFFF], 0x9B
    mov ax, SEGS + 0x1000
    mov es, ax
    mov word [es:0x0000], 0xBCBC
    ; warm-up reads: the lines DS:FFF0-FFFF and DS:10000-1000F (case 7) in the data cache
    mov dx, SEGD
    mov ds, dx
    mov ax, [0xFFFC]
    mov dx, SEGD + 0x1000
    mov ds, dx
    mov ax, [0x0000]
    mov dx, cs
    mov ds, dx

    CASE_BEGIN 1, 13, f1, 0x7777, 0x7777
f1: mov ax, [si]
    CASE_END 1
    CASE_BEGIN 2, 13, f2, 0x7777, 0x7777
    sub si, 2
f2: mov eax, [si]
    CASE_END 2
    CASE_BEGIN 3, 0, 0, 0x4433, 0x7777
    dec si
    mov ax, [si]
    CASE_END 3
    CASE_BEGIN 4, 13, f4, 0x7777, 0x7777
f4: add ax, [si]
    CASE_END 4
    CASE_BEGIN 5, 13, f5, 0x7777, 0x7777
f5: movzx eax, word [si]
    CASE_END 5
    CASE_BEGIN 6, 12, f6, 0x7777, 0x7777
    mov dx, SEGS
    mov ss, dx
    nop
f6: mov ax, [bp]
    CASE_END 6
    CASE_BEGIN 7, 13, f7, 0x7777, 0x0000
    mov ebx, 0x00010000
f7: mov ax, [ebx]
    CASE_END 7
    ; 8: a direct load that fits, then one past the limit: BX is written, AX is not
    CASE_BEGIN 8, 13, f8, 0x7777, 0x2211
    mov bx, [di]
f8: mov ax, [si]
    CASE_END 8
    ; 9: the load past the limit, then a direct load that fits: neither is written
    CASE_BEGIN 9, 13, f9, 0x7777, 0x7777
f9: mov ax, [si]
    mov cx, [di]
    CASE_END 9
    CASE_BEGIN 10, 0, 0, 0x7744, 0x7777
    mov al, [si]
    CASE_END 10
    CASE_BEGIN 11, 13, f11, 0x7777, 0x7777
f11: cmp ax, [si]
    CASE_END 11
    ; 12: an SS-based load past the limit, then a DS-based direct load that fits: interrupt 12
    CASE_BEGIN 12, 12, f12, 0x7777, 0x7777
    mov dx, SEGS
    mov ss, dx
    nop
f12: mov ax, [bp]
    mov cx, [di]
    CASE_END 12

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

; interrupts 12 / 13: record the vector and the pushed IP, resume after the case (CASE_END drops
; the frame)
int12:
    mov word [cs:vec], 12
    jmp short int_common
int13:
    mov word [cs:vec], 13
int_common:
    push bp
    mov bp, sp
    mov bp, [bp + 2]
    mov [cs:fip], bp
    pop bp
    jmp near [cs:resume]

report:
    mov dx, DATA_PORT
    mov ax, [cno]
    out dx, ax
    mov ax, [vec]
    out dx, ax
    mov ax, [fip]
    out dx, ax
    mov ax, [r1]
    out dx, ax
    mov ax, [r2]
    out dx, ax
    mov ax, [e_vec]
    out dx, ax
    mov ax, [e_ip]
    out dx, ax
    mov ax, [e_r1]
    out dx, ax
    mov ax, [e_r2]
    out dx, ax
    mov ax, [vec]
    cmp ax, [e_vec]
    jne .bad
    mov ax, [fip]
    cmp ax, [e_ip]
    jne .bad
    mov ax, [r1]
    cmp ax, [e_r1]
    jne .bad
    mov ax, [r2]
    cmp ax, [e_r2]
    jne .bad
    ret
.bad:
    inc word [errs]
    ret

align 2
errs:   dw 0
cno:    dw 0
vec:    dw 0
fip:    dw 0
resume: dw 0
r1:     dw 0
r2:     dw 0
e_vec:  dw 0
e_ip:   dw 0
e_r1:   dw 0
e_r2:   dw 0
