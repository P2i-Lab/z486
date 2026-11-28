; p2i_dlim_pm.asm - P2i Lab: data reads that run past a segment's limit in 16-bit protected
; mode (Intel486 PRM, MOV / ADD / CMP / MOVZX protected-mode exceptions: #GP(0) for an illegal
; memory operand effective address in the CS, DS, ES, FS or GS segment limit, #SS(0) in the SS
; segment limit; a fault pushes the instruction's IP). Segment 18h: data, base = image + 3000h,
; limit 0FFFh; segment 20h: data (the stack of cases 7 and 14), base = image + 6000h, limit
; 0FFFh. The cases are reads that z486 runs on its direct load path: a word across the limit, a
; word or dword past it (an aligned one whose line is in the data cache: the path's fastest
; form), an ALU read, MOVZX, SS-based reads, a direct load that fits right before or right after
; the faulting one; a byte at 0FFFh and a word at 0FFEh fit.
; Per case (port E4): the case number, the vector taken (0 none, 12, 13), its error code, the
; pushed IP (0 when none), the low word of the destination register after the case (7777h =
; unchanged), the low word of the second register (BX, or CX in cases 9 and 14), then the five
; expected values. A mismatch counts; status E0: 01 when every case matches, FFh otherwise or on
; another exception.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
SCR         equ 0x3000          ; segment 18h's base, relative to the image
STK         equ 0x6000          ; segment 20h's base
STACK0      equ 0x2F00          ; the ring-0 stack (segment 10h)

; CASE_BEGIN n, expected vector, error code, the label of the instruction expected to fault (0:
; none), first register, second register; then the case's instructions, CASE_END n
%macro CASE_BEGIN 6
    mov word [cno], %1
    mov word [vec], 0
    mov word [err], 0
    mov word [fip], 0
    mov word [resume], case_end_%1
    mov word [e_vec], %2
    mov word [e_err], %3
    mov word [e_ip], %4
    mov word [e_r1], %5
    mov word [e_r2], %6
    mov eax, 0x77777777
    mov ebx, 0x77777777
    mov ecx, 0x77777777
    mov dx, 0x18
    mov ds, dx
    mov si, 0x0FFF
    mov di, 0x0FFC
    mov bp, 0x0FFF
    nop
    nop
%endmacro
%macro CASE_END 1
case_end_%1:
    mov dx, 0x10
    mov ds, dx
    mov ss, dx
    mov sp, STACK0
    mov [r1], ax
    mov [r2], bx
%if %1 == 9 || %1 == 14
    mov [r2], cx
%endif
    call report
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    xor eax, eax
    mov ax, cs
    shl eax, 4                      ; the linear address of this image
    mov bx, gdt + 8                 ; every descriptor's base is relative to the image
    mov cx, (gdt_end - gdt) / 8 - 1
rebase:
    call rebase1
    add bx, 8
    loop rebase
    mov edx, eax
    add edx, gdt
    mov [gdtr + 2], edx
    mov edx, eax
    add edx, idt
    mov [idtr + 2], edx
    lgdt [gdtr]
    lidt [idtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x08:pm

rebase1:                            ; add EAX to the base of the descriptor at BX
    xor edx, edx
    mov dh, [bx + 7]
    mov dl, [bx + 4]
    shl edx, 16
    mov dx, [bx + 2]
    add edx, eax
    mov [bx + 2], dx
    shr edx, 16
    mov [bx + 4], dl
    mov [bx + 7], dh
    ret

pm: mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov sp, STACK0
    mov word [errs], 0
    ; the bytes at segment 18h's end and past it (a read that did not fault would take them)
    mov dword [SCR + 0x0FFC], 0x44332211
    mov dword [SCR + 0x1000], 0x88776655
    mov dword [SCR + 0x2000], 0xCCBBAA99
    mov word [STK + 0x0FFE], 0x9A9A
    mov word [STK + 0x1000], 0xBCBC
    ; warm-up reads through segment 10h: the lines of 18h:0FF0 and 18h:2000 in the data cache
    mov ax, [SCR + 0x0FFC]
    mov ax, [SCR + 0x2000]

    CASE_BEGIN 1, 13, 0, f1, 0x7777, 0x7777
f1: mov ax, [si]
    CASE_END 1
    CASE_BEGIN 2, 13, 0, f2, 0x7777, 0x7777
f2: mov ax, [si + 1]
    CASE_END 2
    CASE_BEGIN 3, 13, 0, f3, 0x7777, 0x7777
f3: mov eax, [si - 2]
    CASE_END 3
    CASE_BEGIN 4, 0, 0, 0, 0x4433, 0x7777
    mov ax, [si - 1]
    CASE_END 4
    CASE_BEGIN 5, 13, 0, f5, 0x7777, 0x7777
f5: add ax, [si]
    CASE_END 5
    CASE_BEGIN 6, 13, 0, f6, 0x7777, 0x7777
f6: movzx eax, word [si]
    CASE_END 6
    CASE_BEGIN 7, 12, 0, f7, 0x7777, 0x7777
    mov dx, 0x20
    mov ss, dx
    mov sp, 0x0F00
f7: mov ax, [bp]
    CASE_END 7
    ; 8: a direct load that fits, then one across the limit: BX is written, AX is not
    CASE_BEGIN 8, 13, 0, f8, 0x7777, 0x2211
    mov bx, [di]
f8: mov ax, [si]
    CASE_END 8
    ; 9: the load across the limit, then a direct load that fits: neither is written
    CASE_BEGIN 9, 13, 0, f9, 0x7777, 0x7777
f9: mov ax, [si]
    mov cx, [di]
    CASE_END 9
    ; 10: an aligned word wholly past the limit (disp16 only), its line in the cache
    CASE_BEGIN 10, 13, 0, f10, 0x7777, 0x7777
f10: mov ax, [0x2000]
    CASE_END 10
    ; 11: the same right after a direct load that fits (its write-back beside the faulting load)
    CASE_BEGIN 11, 13, 0, f11, 0x7777, 0x2211
    mov bx, [di]
f11: mov ax, [0x2000]
    CASE_END 11
    CASE_BEGIN 12, 0, 0, 0, 0x7744, 0x7777
    mov al, [si]
    CASE_END 12
    ; 13: an aligned word wholly past the limit through a base register, its line in the cache
    CASE_BEGIN 13, 13, 0, f13, 0x7777, 0x2000
    mov bx, 0x2000
f13: cmp ax, [bx]
    CASE_END 13
    ; 14: an SS-based load past the limit, then a DS-based direct load that fits: #SS
    CASE_BEGIN 14, 12, 0, f14, 0x7777, 0x7777
    mov dx, 0x20
    mov ss, dx
    mov sp, 0x0F00
f14: mov ax, [bp]
    mov cx, [di]
    CASE_END 14
    ; 15: a direct MOV of an aligned word wholly past the limit through a base register, its
    ; line in the cache (the load's write-back would be at once)
    CASE_BEGIN 15, 13, 0, f15, 0x7777, 0x2000
    mov bx, 0x2000
f15: mov ax, [bx]
    CASE_END 15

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

; #SS / #GP: record the vector, the error code and the pushed IP, resume after the case
; (CASE_END drops the frame and reloads DS / SS / SP)
h_ss:
    mov dx, 0x10
    mov ds, dx
    mov word [vec], 12
    jmp short h_common
h_gp:
    mov dx, 0x10
    mov ds, dx
    mov word [vec], 13
h_common:
    pop dx
    mov [err], dx
    pop dx
    mov [fip], dx
    jmp near [resume]
h_other:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

report:
    mov dx, DATA_PORT
    mov ax, [cno]
    out dx, ax
    mov ax, [vec]
    out dx, ax
    mov ax, [err]
    out dx, ax
    mov ax, [fip]
    out dx, ax
    mov ax, [r1]
    out dx, ax
    mov ax, [r2]
    out dx, ax
    mov ax, [e_vec]
    out dx, ax
    mov ax, [e_err]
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
    mov ax, [err]
    cmp ax, [e_err]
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

align 4
gdtr:     dw gdt_end - gdt - 1
          dd gdt
idtr:     dw idt_end - idt - 1
          dd idt
errs:     dw 0
cno:      dw 0
vec:      dw 0
err:      dw 0
fip:      dw 0
resume:   dw 0
r1:       dw 0
r2:       dw 0
e_vec:    dw 0
e_err:    dw 0
e_ip:     dw 0
e_r1:     dw 0
e_r2:     dw 0

align 8
gdt:      dq 0
          dw 0xFFFF, 0x0000                 ; 08h: 16-bit code, ring 0
          db 0x00, 0x9B, 0x00, 0x00
          dw 0xFFFF, 0x0000                 ; 10h: 16-bit data, ring 0
          db 0x00, 0x93, 0x00, 0x00
          dw 0x0FFF, SCR                    ; 18h: data, 4 KB
          db 0x00, 0x93, 0x00, 0x00
          dw 0x0FFF, STK                    ; 20h: data (a stack), 4 KB
          db 0x00, 0x93, 0x00, 0x00
gdt_end:

align 8
idt:
%assign v 0
%rep 0x20
%if v == 0x0C
          dw h_ss, 0x08
          db 0, 0x86
          dw 0
%elif v == 0x0D
          dw h_gp, 0x08
          db 0, 0x86
          dw 0
%else
          dw h_other, 0x08
          db 0, 0x86
          dw 0
%endif
%assign v v + 1
%endrep
idt_end:
