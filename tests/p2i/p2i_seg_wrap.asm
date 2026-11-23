; P2i Lab: operands in several parts that reach the end of a 64 KB segment, 16-bit real-mode
; code. On a 386 or a 486 any part of an operand beyond offset FFFFh raises interrupt 13.
; The data port E4 gets one word per case: the case number, then 1 if interrupt 13 was raised
; (2 for interrupt 5).
;   1  LES BX, [FFFEh]        (offset word at FFFEh, selector word at 10000h)
;   2  MOV EAX, [FFFEh]       (one double word across the limit)
;   3  FSTP tword [FFF8h]     (the last word at 10000h)
;   4  FLD tword [FFF8h]
;   5  FSTP qword [FFFCh]     (the high double word at 10000h)
;   6  FLD qword [FFFCh]
;   7  BOUND AX, [FFFEh]      (the upper bound at 10000h)
;   8  MOV AX, [FFFFh]   9  MOV EAX, [FFFFh]   10  MOV EAX, [FFFDh]
;   11 MOV [FFFFh], AX   12 MOV [FFFEh], EAX   13 ADD EAX, [FFFEh]   14 PUSH dword [FFFEh]
; Status port E0: 01 at the end (the cases are reported, not judged).

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

%macro CASE 2               ; case number, instruction (its length is skipped by the handler)
    mov byte [gp_seen], 0
    mov word [skip], %%after - %%ins
%%ins:
    %2
%%after:
    mov al, [gp_seen]
    mov ah, %1
    mov dx, DATA_PORT
    out dx, ax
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
    mov word [fs:5*4], br_handler
    mov [fs:5*4 + 2], cs
    fninit
    fld1
    fld1
    xor ax, ax
    mov word [0xFFFE], 0x0010

    mov si, 0xFFFE
    CASE 1, {les bx, [si]}
    mov ax, cs
    mov es, ax
    CASE 2, {mov eax, [si]}
    mov si, 0xFFF8
    CASE 3, {fstp tword [si]}
    CASE 4, {fld tword [si]}
    mov si, 0xFFFC
    CASE 5, {fstp qword [si]}
    CASE 6, {fld qword [si]}
    mov si, 0xFFFE
    mov ax, 0x0010
    CASE 7, {bound ax, [si]}
    mov si, 0xFFFF
    CASE 8, {mov ax, [si]}
    CASE 9, {mov eax, [si]}
    mov si, 0xFFFD
    CASE 10, {mov eax, [si]}
    mov si, 0xFFFF
    CASE 11, {mov [si], ax}
    mov si, 0xFFFE
    CASE 12, {mov [si], eax}
    CASE 13, {add eax, [si]}
    CASE 14, {push dword [si]}

    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

br_handler:                 ; interrupt 5 (BOUND): reported as 2, the instruction skipped
    push bp
    mov bp, sp
    push ax
    mov ax, [cs:skip]
    add [bp + 2], ax
    pop ax
    pop bp
    mov byte [cs:gp_seen], 2
    iret

gp_handler:
    push bp
    mov bp, sp
    push ax
    mov ax, [cs:skip]
    add [bp + 2], ax
    pop ax
    pop bp
    mov byte [cs:gp_seen], 1
    iret

align 4
skip    dw 0
gp_seen db 0
