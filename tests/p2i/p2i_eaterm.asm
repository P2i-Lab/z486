; p2i_eaterm.asm - P2i Lab: the linear address of an instruction's first access (address_unit.sv, issue_mem_linear)
;
; The stack's address, a moffs address and a ModR/M address are formed in one select whose upper half waits for the
; carry of the 16-bit form's low half. This program runs, in real mode, with segment bases whose low 16 bits are not
; zero (DS 20010h, SS 30030h, ES 41230h), what can mix them up:
;   1  POP m16 / m32: the first access is the stack's while the ModR/M offset (up to FFFEh) would carry out of 16 bits
;   2  PUSH m16 / m32: the first access is the operand's, the second the stack's
;   3  MOV to and from a moffs address, 16-bit and 32-bit address sizes
;   4  32-bit forms: an index without a base, with a displacement, a SIB byte without index whose scale is not 1 (the
;      manual leaves it open; the 80386 scales the base: SingleStepTests)
; Every case: the value that must arrive, the offset it must arrive at, SP, and the words beside it.
; Port E4: 1, the number of checks, the number of errors, the first error (round << 16 | case). Port E0: 01 = passed.

BITS 16
org 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
DSEG equ 0x2001
SSEG equ 0x3003
ESEG equ 0x4123
SP0  equ 0x0100

; %1 case, %2 word found, %3 word expected; nothing here touches the stack, whose words the cases read again
%macro CHECKW 3
    mov ax, %2
    cmp ax, %3
    CHECKZ %1
%endmacro
; %1 case; ZF = as expected
%macro CHECKZ 1
    je %%ok
    mov dx, %1
    mov word [cs:back], %%ok
    jmp wrong
%%ok:
    inc word [cs:n_chk]
%endmacro

start:
    cli
    cld
    mov ax, DSEG
    mov ds, ax
    mov ax, ESEG
    mov es, ax
    mov ax, SSEG
    mov ss, ax
    mov sp, SP0
    xor ax, ax
    mov [cs:n_chk], ax
    mov [cs:n_err], ax
    mov [cs:first], ax
    mov [cs:first+2], ax
    mov word [cs:round], 0
next_round:
    mov si, [cs:round]
    shl si, 1
    mov bx, [cs:si+offs]                ; the operand's offset of this round
    ; ---- 1: POP m
    mov sp, SP0
    mov word [ss:SP0-2], 0x1111
    mov word [ss:SP0], 0x5A3C
    mov word [ss:SP0+2], 0x96E1
    mov word [ss:SP0+4], 0x7788
    mov word [bx], 0xDEAD
    nop
    nop
    pop word [bx]
    CHECKW 1, [bx], 0x5A3C
    CHECKW 2, sp, SP0+2
    mov sp, SP0
    mov si, 0x0040
    sub bx, si
    mov word [bx+si], 0xDEAD
    pop word [bx+si]                    ; base + index, the sum modulo 64K
    CHECKW 3, [bx+si], 0x5A3C
    add bx, si
    mov sp, SP0
    sub bx, 0x7F
    mov word [bx+0x7F], 0xDEAD
    pop word [bx+0x7F]                  ; base + displacement
    CHECKW 4, [bx+0x7F], 0x5A3C
    add bx, 0x7F
    cmp bx, 0xFFFC
    ja .no32
    mov sp, SP0
    mov dword [bx], 0xDEADBEEF
    pop dword [bx]
    CHECKW 5, [bx], 0x5A3C
    CHECKW 6, [bx+2], 0x96E1
    CHECKW 7, sp, SP0+4
.no32:
    ; ---- 1 again through ES and with EBP-based ModR/M (SS by default)
    mov sp, SP0
    mov word [es:bx], 0xDEAD
    pop word [es:bx]
    CHECKW 8, [es:bx], 0x5A3C
    cmp bx, SP0+0x10
    jb .nobp                            ; not over the stack's own words
    mov bp, bx
    mov sp, SP0
    mov word [bp], 0xDEAD
    pop word [bp]
    CHECKW 9, [bp], 0x5A3C
.nobp:
    ; ---- 2: PUSH m
    mov sp, SP0
    mov word [bx], 0xC3A5
    mov word [ss:SP0-2], 0
    push word [bx]
    CHECKW 10, [ss:SP0-2], 0xC3A5
    CHECKW 11, sp, SP0-2
    push word [bx]
    pop word [es:bx]
    CHECKW 12, [es:bx], 0xC3A5
    cmp bx, 0xFFFC
    ja .no32b
    mov sp, SP0
    mov dword [bx], 0x13572468
    push dword [bx]
    CHECKW 13, [ss:SP0-4], 0x2468
    CHECKW 14, [ss:SP0-2], 0x1357
    pop dword [es:bx]
    CHECKW 15, [es:bx+2], 0x1357
.no32b:
    ; ---- 3: moffs
    mov sp, SP0
    mov ax, bx
    xor ax, 0x3535
    mov [0xFFF2], ax                    ; A3: base 20010h + FFF2h = 30002h
    mov cx, ax
    xor ax, ax
    mov ax, [0xFFF2]
    cmp ax, cx
    CHECKZ 16
    mov [es:0xEDD0], ax                 ; 41230h + EDD0h = 50000h
    xor ax, ax
    mov ax, [es:0xEDD0]
    cmp ax, cx
    CHECKZ 17
    mov [dword 0x0000FFF4], ax          ; the same with a 32-bit moffs
    xor ax, ax
    mov ax, [dword 0x0000FFF4]
    cmp ax, cx
    CHECKZ 18
    ; ---- 4: 32-bit forms
    movzx esi, bx
    movzx ebx, bx
    mov word [bx], 0x4D4D
    mov eax, esi
    shr eax, 1                          ; offsets are even
    mov cx, [nosplit eax*2]             ; an index, no base, scaled, disp32 0
    cmp cx, 0x4D4D
    CHECKZ 19
    sub eax, 8
    mov cx, [nosplit eax*2+16]          ; with a displacement
    cmp cx, 0x4D4D
    CHECKZ 20
    mov cx, [ebx]
    cmp cx, 0x4D4D
    CHECKZ 21
    mov ebx, esi
    shr ebx, 1
    db 0x67, 0x8B, 0x0C, 0x63           ; mov cx, [ebx*2]: a SIB byte without index whose scale is 2 scales the base
    cmp cx, 0x4D4D
    CHECKZ 22
    sub ebx, 4
    db 0x67, 0x8B, 0x4C, 0x63, 0x08     ; the same with a displacement byte of 8
    cmp cx, 0x4D4D
    CHECKZ 23
    mov edi, 4
    mov ebx, esi
    sub ebx, 16
    mov cx, [ebx+edi*4]
    cmp cx, 0x4D4D
    CHECKZ 24
    inc word [cs:round]
    cmp word [cs:round], (offs_end - offs) / 2
    jb next_round
    ; ---- the end
    mov eax, 1
    out DATA_PORT, eax
    movzx eax, word [cs:n_chk]
    out DATA_PORT, eax
    movzx eax, word [cs:n_err]
    out DATA_PORT, eax
    mov eax, [cs:first]
    out DATA_PORT, eax
    mov al, 0x01
    cmp word [cs:n_err], 0
    je .ok
    mov al, 0xFF
.ok:
    out STATUS_PORT, al
    hlt
    jmp $

; DX = case; back to [cs:back]
wrong:
    cmp word [cs:n_err], 0
    jne .n
    mov [cs:first], dx
    mov dx, [cs:round]
    mov [cs:first+2], dx
.n: inc word [cs:n_err]
    jmp word [cs:back]

align 4
n_chk:  dw 0
n_err:  dw 0
first:  dd 0
round:  dw 0
back:   dw 0
offs:   dw 0x0400, 0x0FF0, 0x7FFE, 0x8000, 0xFFC0, 0xFFCE, 0xFFD0, 0xFFD2, 0xFFE0, 0xFFEE, 0xFFF0, 0xFFF8, 0xFFFA, 0xFFFC, 0xFFFE
offs_end:
