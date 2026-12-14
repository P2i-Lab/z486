; p2i_xrd1.asm - P2i Lab (xrd1, 2026-12-14): the x87 m32 loads (FLD m32, FADD / FMUL / FSUB / FCOM /
; FDIVR m32, FILD m32, FIADD m32) whose operand the Fast core reads at the instruction's issue. 16-bit
; protected mode, as p2i_dlim_pm.asm: segment 18h data, base = image + 3000h, limit 0FFFh; segment 20h
; data (a stack), base = image + 6000h, limit 0FFFh; segment 10h data, the whole image.
; Part A (cases 1-15), segment limits: an operand that fits (0FFCh) loads; one across the limit or past
; it (#GP(0), #SS(0) for SS) pushes the instruction's IP and leaves the FPU's stack as it was; a load
; that fits right before or right after a faulting one; operands whose line is in the data cache.
; Part B (cases 16-31, 34-37), values through segment 10h: operands in lines the data cache never held (the
; first touch of each line), operands not at a dword's address (+1, +2, +3, across a 16-byte line), an
; operand written right before (MOV, FSTP m32, FST m32, REP MOVSD), loads back to back, FCOM m32.
; Per case (port E4): the case number, the vector taken (0 none, 12, 13), its error code, the pushed
; IP (0 when none), R1, R2, then the five expected values. Part A: R1 = the FPU's TOP after the case
; (0: nothing loaded, 7: one value), R2 = the low word of that value (FSTP / FISTP m32; 7777h when
; none). Part B: R1, R2 = the low and high words of the value; the TOP must be 7 (else R1 = R2 = 0EEEEh).
; Cases 32-33 (part A's kind): through ES. Cases 34-37: 32-bit addressing, FS, base + index + displacement, behind FSQRT.
; A mismatch counts; status E0: 01 when every case matches, FFh otherwise or on another exception.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
SCR         equ 0x3000          ; segment 18h's base, relative to the image
STK         equ 0x6000          ; segment 20h's base
STACK0      equ 0x2F00          ; the ring-0 stack (segment 10h)

; CASE_BEGIN n, expected vector, error code, the label of the instruction expected to fault (0: none),
; expected R1, expected R2; then the case's instructions (DS = 18h), CASE_END n, kind (0: FSTP m32, 1: FISTP m32)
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
    fninit
    mov dx, 0x18
    mov ds, dx
    mov si, 0x0FFF
    mov di, 0x0FFC
    mov bp, 0x0FFF
    nop
    nop
%endmacro
%macro CASE_END 2
case_end_%1:
    mov dx, 0x10
    mov ds, dx
    mov es, dx
    mov ss, dx
    mov sp, STACK0
    mov word [r2], 0x7777
    fnstsw ax
    shr ax, 11
    and ax, 7
    mov [r1], ax
    jz %%none
%if %2 == 0
    fstp dword [res]
%else
    fistp dword [res]
%endif
    mov ax, [res]
    mov [r2], ax
%%none:
    call report
%endmacro

; VCASE_BEGIN n, expected dword; the case's instructions (DS = 10h, one value left on the stack);
; VCASE_END n, kind (0: FSTP m32, 1: FISTP m32)
%macro VCASE_BEGIN 2
    mov word [cno], %1
    mov word [vec], 0
    mov word [err], 0
    mov word [fip], 0
    mov word [resume], case_end_%1
    mov word [e_vec], 0
    mov word [e_err], 0
    mov word [e_ip], 0
    mov word [e_r1], (%2) & 0xFFFF
    mov word [e_r2], ((%2) >> 16) & 0xFFFF
    fninit
    nop
    nop
%endmacro
%macro VCASE_END 2
case_end_%1:
    mov dx, 0x10
    mov ds, dx
    mov es, dx
    mov ss, dx
    mov sp, STACK0
    mov word [r1], 0xEEEE
    mov word [r2], 0xEEEE
    fnstsw ax
    shr ax, 11
    and ax, 7
    cmp ax, 7
    jne %%bad
%if %2 == 0
    fstp dword [res]
%else
    fistp dword [res]
%endif
    mov ax, [res]
    mov [r1], ax
    mov ax, [res + 2]
    mov [r2], ax
%%bad:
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
    fninit
    ; the bytes at segment 18h's end and past it (a read that did not fault would take them)
    mov dword [SCR + 0x0FFC], 0x44332211
    mov dword [SCR + 0x1000], 0x48776655
    mov dword [SCR + 0x2000], 0x4CBBAA99
    mov dword [STK + 0x0FFC], 0x45AA9A9A
    mov dword [STK + 0x1000], 0x46BCBCBC
    ; their lines in the data cache (reads through segment 10h)
    mov ax, [SCR + 0x0FFC]
    mov ax, [SCR + 0x1000]
    mov ax, [SCR + 0x2000]
    mov ax, [STK + 0x0FFC]
    mov ax, [STK + 0x1000]

    ; ---------------------------------------------------------------- part A: segment limits
    CASE_BEGIN 1, 0, 0, 0, 7, 0x2211
    fld dword [di]
    CASE_END 1, 0
    CASE_BEGIN 2, 13, 0, f2, 0, 0x7777
f2: fld dword [si]
    CASE_END 2, 0
    CASE_BEGIN 3, 13, 0, f3, 0, 0x7777
f3: fld dword [si - 2]
    CASE_END 3, 0
    CASE_BEGIN 4, 0, 0, 0, 7, 0x2211
    fldz
    fadd dword [di]
    CASE_END 4, 0
    CASE_BEGIN 5, 13, 0, f5, 7, 0x0000
    fldz
f5: fadd dword [si]
    CASE_END 5, 0
    ; 6: an aligned operand wholly past the limit (disp16 only), its line in the cache
    CASE_BEGIN 6, 13, 0, f6, 7, 0x0000
    fld1
f6: fmul dword [0x2000]
    CASE_END 6, 0
    ; 7: SS-based, past the limit: #SS
    CASE_BEGIN 7, 12, 0, f7, 0, 0x7777
    mov dx, 0x20
    mov ss, dx
    mov sp, 0x0F00
f7: fld dword [bp]
    CASE_END 7, 0
    ; 8: a load that fits, then one past the limit: the first one stays loaded
    CASE_BEGIN 8, 13, 0, f8, 7, 0x2211
    fld dword [di]
f8: fld dword [si]
    CASE_END 8, 0
    ; 9: the load past the limit, then one that fits: neither loads
    CASE_BEGIN 9, 13, 0, f9, 0, 0x7777
f9: fld dword [si]
    fld dword [di]
    CASE_END 9, 0
    CASE_BEGIN 10, 0, 0, 0, 7, 0x2211
    fild dword [di]
    CASE_END 10, 1
    CASE_BEGIN 11, 13, 0, f11, 0, 0x7777
f11: fild dword [si - 1]
    CASE_END 11, 1
    CASE_BEGIN 12, 0, 0, 0, 7, 0x2211
    fldz
    fiadd dword [di]
    CASE_END 12, 1
    CASE_BEGIN 13, 13, 0, f13, 7, 0x0000
    fldz
f13: fcom dword [si]
    CASE_END 13, 0
    ; 14: an aligned operand wholly past the limit through a base register, its line in the cache
    CASE_BEGIN 14, 13, 0, f14, 0, 0x7777
    mov bx, 0x2000
f14: fld dword [bx]
    CASE_END 14, 0
    CASE_BEGIN 15, 0, 0, 0, 7, 0x2211
    fld1
    fdivr dword [di]
    CASE_END 15, 0

    ; ---------------------------------------------------------------- part B: values (DS = 10h)
    ; lines the data cache never held
    VCASE_BEGIN 16, 0x3F9E0419
    fld dword [cold0]
    VCASE_END 16, 0
    VCASE_BEGIN 17, 0xC1A2B3C4
    fld dword [cold1 + 1]
    VCASE_END 17, 0
    VCASE_BEGIN 18, 0x42F6E979
    fldz
    fadd dword [cold2]
    VCASE_END 18, 0
    VCASE_BEGIN 19, 0xBF2AAAAB
    fld1
    fmul dword [cold3]
    VCASE_END 19, 0
    VCASE_BEGIN 20, 0x12345679
    fild dword [cold4]
    VCASE_END 20, 1
    ; operands not at a dword's address, their lines in the cache
    mov ax, [warm]
    mov ax, [warm + 0x10]
    VCASE_BEGIN 21, 0x43424140
    fld dword [warm + 1]
    VCASE_END 21, 0
    VCASE_BEGIN 22, 0x44434241
    fld dword [warm + 2]
    VCASE_END 22, 0
    VCASE_BEGIN 23, 0x45444342
    fld dword [warm + 3]
    VCASE_END 23, 0
    VCASE_BEGIN 24, 0x504F4E4D
    fld dword [warm + 0x0E]
    VCASE_END 24, 0
    ; an operand written right before
    VCASE_BEGIN 25, 0x40490FDB
    mov dword [stl], 0x40490FDB
    fld dword [stl]
    VCASE_END 25, 0
    VCASE_BEGIN 26, 0xC0F80000
    fld dword [cst1]
    fstp dword [stl + 4]
    fld dword [stl + 4]
    VCASE_END 26, 0
    VCASE_BEGIN 27, 0x40400000
    fld dword [cst2]
    fst dword [stl + 8]
    fadd dword [stl + 8]
    VCASE_END 27, 0
    VCASE_BEGIN 28, 0x12345678
    mov dword [stl + 12], 0x12345678
    fild dword [stl + 12]
    VCASE_END 28, 1
    ; loads back to back: 8 + 4 - 2 = 10, times 0.5 = 5; then a copy by REP MOVSD read at once
    VCASE_BEGIN 29, 0x40A00000
    fld dword [cst3]
    fadd dword [cst4]
    fsub dword [cst5]
    fmul dword [cst6]
    VCASE_END 29, 0
    VCASE_BEGIN 30, 0x3F000000
    mov si, cst3
    mov di, dst
    mov cx, 4
    rep movsd
    fld dword [dst + 12]
    VCASE_END 30, 0
    ; FCOM m32 then FNSTSW: C3 C2 C0 of 1.5 against 2 (less: C0) give the value 1.0 (else 0 or 2)
    VCASE_BEGIN 31, 0x3F800000
    fld dword [cst2]
    fcom dword [cst5]
    fnstsw ax
    fstp st0
    and ah, 0x45
    cmp ah, 0x01
    fld1
    je .c31
    fadd st0, st0
.c31:
    VCASE_END 31, 0

    ; ---------------------------------------------------------------- more forms
    ; 32, 33: through ES (segment 20h, limit 0FFFh): fits; across the limit: #GP (not #SS)
    CASE_BEGIN 32, 0, 0, 0, 7, 0x9A9A
    mov dx, 0x20
    mov es, dx
    fld dword [es:0x0FFC]
    CASE_END 32, 0
    CASE_BEGIN 33, 13, 0, f33, 0, 0x7777
    mov dx, 0x20
    mov es, dx
f33: fld dword [es:0x0FFE]
    CASE_END 33, 0
    ; 34: 32-bit addressing with a scaled index; 35: FS; 36: base + index + displacement (16-bit)
    VCASE_BEGIN 34, 0x46454443
    xor ebx, ebx
    mov bx, warm
    mov esi, 1
    fld dword [ebx + esi * 4]
    VCASE_END 34, 0
    VCASE_BEGIN 35, 0x3FC00000
    fld dword [fs:cst2]
    VCASE_END 35, 0
    VCASE_BEGIN 36, 0x46454443
    mov bx, warm
    mov si, 2
    fld dword [bx + si + 2]
    VCASE_END 36, 0
    ; 37: behind FSQRT, m32 arithmetic back to back: sqrt(4) = 2, + 8, * 0.5, - 2 = 3
    VCASE_BEGIN 37, 0x40400000
    fld dword [cst4]
    fsqrt
    fadd dword [cst3]
    fmul dword [cst6]
    fsub dword [cst5]
    VCASE_END 37, 0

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
res:      dd 0

align 16
cst1:       dd 0xC0F80000             ; -7.75
cst2:       dd 0x3FC00000             ; 1.5
cst3:       dd 0x41000000             ; 8
cst4:       dd 0x40800000             ; 4
cst5:       dd 0x40000000             ; 2
cst6:       dd 0x3F000000             ; 0.5
align 16
stl:      times 4 dd 0
dst:      times 4 dd 0
align 16
warm:     db 0x3F, 0x40, 0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4A, 0x4B, 0x4C, 0x4D, 0x4E
          db 0x4F, 0x50, 0x51, 0x52, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5A, 0x5B, 0x5C, 0x5D, 0x5E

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

; lines no instruction touches before its case (each in a 64-byte block of its own)
align 64
cold0:    dd 0x3F9E0419
          times 15 dd 0
cold1:    db 0x00, 0xC4, 0xB3, 0xA2, 0xC1, 0x00, 0x00, 0x00
          times 14 dd 0
cold2:    dd 0x42F6E979
          times 15 dd 0
cold3:    dd 0xBF2AAAAB
          times 15 dd 0
cold4:    dd 0x12345679
          times 15 dd 0
