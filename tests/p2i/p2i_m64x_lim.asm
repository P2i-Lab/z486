; p2i_m64x_lim.asm - P2i Lab (2026-12-11, characterisation; the check of m64x's segment rule): x87 m64 loads near a
; segment's limit in 16-bit protected mode (Intel486 PRM, FLD / FADD m64 protected-mode exceptions: #GP(0) for an illegal
; memory operand effective address in the DS, ES, FS or GS segment limit; the fault pushes the instruction's IP and the
; instruction changes nothing). Segment 18h: data, base = image + 3100h (its limit is not a page end), limit 0FFFh. The
; operands' lines are in the data cache (warm reads through segment 10h): the loads' fastest form. Cases: an aligned operand
; ending at the limit (0FF8h: fits, the two-dword read at the edge), aligned ones whose high dword passes it (0FFCh: #GP),
; misaligned ones (0FF9h, 0FFAh, 0FFEh: #GP; 0FF7h: fits), aligned ones inside (0FF0h, 0FF4h), one past the limit (1000h),
; FADD / FMUL / FCOMP forms, 32-bit addressing ([ESI]), and in segment 10h (limit FFFFh) the 16-bit offsets FFF0h and FFF8h
; (no two-dword read at FFF8h-FFFFh in 16-bit addressing). Per case (port E4): the case number, the vector taken (0 none,
; 12, 13), its error code, the pushed IP (0 when none), the FPU's status and tag words, ST(0) as a double (four words). The
; words are compared between versions (the overlay 9F6's two reads, m64x, m64x off); +p2i_room8_break (the segment rule
; left out) must change them: the high dword past the limit read with no fault. Status E0: 01 at the end, FFh on an
; unexpected exception.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
SCR         equ 0x3100          ; segment 18h's base, relative to the image
STACK0      equ 0x2F00          ; the ring-0 stack (segment 10h)

; MCASE n, segment, offset (SI and ESI), the instruction (its operand at [si] or [esi]): FNINIT, ST(0) = 3, then the
; instruction with DS = the segment; a fault resumes at the case's end
%macro MCASE 4
    mov word [cno], %1
    mov word [vec], 0
    mov word [err], 0
    mov word [fip], 0
    mov word [resume], case_end_%1
    fninit
    fld dword [r3]
    mov esi, %3
    mov dx, %2
    mov ds, dx
    %4
case_end_%1:
    mov dx, 0x10
    mov ds, dx
    mov ss, dx
    mov sp, STACK0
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
    ; segment 18h's last 16 bytes and the 8 past it: every dword different (all valid doubles at the offsets used)
    mov dword [SCR + 0x0FF0], 0x11111111
    mov dword [SCR + 0x0FF4], 0x3FF22222
    mov dword [SCR + 0x0FF8], 0x33333333
    mov dword [SCR + 0x0FFC], 0x40044444
    mov dword [SCR + 0x1000], 0x40155555
    mov dword [SCR + 0x1004], 0x66666666
    mov dword [0xFFF0], 0x77777777
    mov dword [0xFFF4], 0x40288888
    mov dword [0xFFF8], 0x99999999
    mov dword [0xFFFC], 0x403AAAAA
    ; warm-up reads through segment 10h: the lines in the data cache
    mov ax, [SCR + 0x0FF0]
    mov ax, [SCR + 0x1000]
    mov ax, [0xFFF0]

    MCASE 1, 0x18, 0x0FF8, {fld qword [si]}
    MCASE 2, 0x18, 0x0FFC, {fld qword [si]}
    MCASE 3, 0x18, 0x0FF9, {fld qword [si]}
    MCASE 4, 0x18, 0x0FF7, {fld qword [si]}
    MCASE 5, 0x18, 0x0FF0, {fld qword [si]}
    MCASE 6, 0x18, 0x0FF4, {fld qword [si]}
    MCASE 7, 0x18, 0x0FFC, {fadd qword [si]}
    MCASE 8, 0x18, 0x0FF8, {fmul qword [si]}
    MCASE 9, 0x18, 0x0FFC, {fcomp qword [si]}
    MCASE 10, 0x18, 0x0FFA, {fld qword [si]}
    MCASE 11, 0x18, 0x0FFE, {fld qword [si]}
    MCASE 12, 0x18, 0x1000, {fld qword [si]}
    MCASE 13, 0x18, 0x0FF8, {fld qword [esi]}
    MCASE 14, 0x18, 0x0FFC, {fld qword [esi]}
    MCASE 15, 0x18, 0x0FF4, {fsub qword [esi]}
    MCASE 16, 0x10, 0xFFF0, {fld qword [si]}
    MCASE 17, 0x10, 0xFFF8, {fld qword [si]}
    MCASE 18, 0x10, 0xFFF8, {fdivr qword [si]}
    MCASE 19, 0x18, 0x0FF8, {fld qword [si]}
    MCASE 20, 0x18, 0x0FFC, {fld qword [si]}

    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

; (the case's end drops the frame and reloads DS / SS / SP)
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
    fnstenv [env]
    mov ax, [env + 2]
    out dx, ax
    mov ax, [env + 4]
    out dx, ax
    fstp qword [fv]
    mov ax, [fv]
    out dx, ax
    mov ax, [fv + 2]
    out dx, ax
    mov ax, [fv + 4]
    out dx, ax
    mov ax, [fv + 6]
    out dx, ax
    ret

align 4
gdtr:     dw gdt_end - gdt - 1
          dd gdt
idtr:     dw idt_end - idt - 1
          dd idt
r3:       dd 3.0
fv:       dd 0, 0
env:      times 14 db 0
cno:      dw 0
vec:      dw 0
err:      dw 0
fip:      dw 0
resume:   dw 0

align 8
gdt:      dq 0
          dw 0xFFFF, 0x0000                 ; 08h: 16-bit code, ring 0
          db 0x00, 0x9B, 0x00, 0x00
          dw 0xFFFF, 0x0000                 ; 10h: 16-bit data, ring 0
          db 0x00, 0x93, 0x00, 0x00
          dw 0x0FFF, SCR                    ; 18h: data, 4 KB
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
