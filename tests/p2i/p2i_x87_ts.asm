; P2i Lab: an x87 instruction right behind an instruction that sets CR0.TS (LMSW, MOV CR0) or
; CR0.EM must raise #NM (vector 7) on a 486, whatever path the core gives it. z486's direct x87
; paths decide at the issue, which overlaps the last word of the instruction before: an x87
; instruction issued in the cycle of LMSW's CR0 write saw TS still clear and ran without the trap.
; Each case sets TS (or EM), then runs one x87 instruction of a direct form (register forms, FLD
; ST(i), FNSTSW AX, FNSTCW / FLDCW m16, loads and arithmetic with m32 / m64, stores m32 / m64 /
; m80), the last four with the FPU busy (an FDIV before). The handler clears EM and TS, counts
; the trap and returns to the instruction, which then runs. The count after each case (one trap
; per case) and the results are compared with a 486's.
; Status port E0: 01 pass, FF fail (port E4 then: the index of the first wrong double word, its
; value, low word first, then the expected value).

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

    jmp near start
times 0x100 - ($ - $$) db 0

%macro TSON 0
    smsw ax
    or al, 8
    lmsw ax
%endmacro

%macro RECORD 0                 ; the count of vector-7 traps so far
    movzx eax, word [nmcnt]
    mov [di], eax
    add di, 4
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
    mov word [fs:7*4], nm7
    mov [fs:7*4 + 2], cs
    mov word [nmcnt], 0
    mov di, res

    ; 1: FCHS
    fninit
    fld dword [c2]
    TSON
    fchs                        ; -2
    RECORD
    fstp dword [di]
    add di, 4

    ; 2: FADD ST(0), ST(1)
    fninit
    fld dword [c1]
    fld dword [c2]
    TSON
    fadd st0, st1               ; 3 1
    RECORD
    fstp dword [di]
    fstp dword [di + 4]
    add di, 8

    ; 3: FXCH ST(1)
    fninit
    fld dword [c1]
    fld dword [c2]
    TSON
    fxch st1                    ; 1 2
    RECORD
    fstp dword [di]
    fstp dword [di + 4]
    add di, 8

    ; 4: FLD ST(1)
    fninit
    fld dword [c3]
    fld dword [c4]
    TSON
    fld st1                     ; 3 4 3
    RECORD
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    add di, 12

    ; 5: FNSTSW AX
    fninit
    fld dword [c1]
    TSON
    fnstsw ax                   ; 3800h
    and eax, 0x0000FFFF
    mov [di], eax
    add di, 4
    RECORD
    fstp st0

    ; 6: FNSTCW m16
    fninit
    mov word [cwbuf], 0x5555
    TSON
    fnstcw [cwbuf]              ; 037Fh
    RECORD
    movzx eax, word [cwbuf]
    mov [di], eax
    add di, 4

    ; 7: FLDCW m16
    fninit
    mov word [cwbuf], 0x0F7F
    TSON
    fldcw [cwbuf]
    RECORD
    fnstcw [cwbuf2]             ; 0F7Fh
    movzx eax, word [cwbuf2]
    mov [di], eax
    add di, 4

    ; 8: FLD m32
    fninit
    TSON
    fld dword [c4]
    RECORD
    fstp dword [di]
    add di, 4

    ; 9: FADD m32
    fninit
    fld dword [c3]
    TSON
    fadd dword [c4]             ; 7
    RECORD
    fstp dword [di]
    add di, 4

    ; 10: FLD m64
    fninit
    TSON
    fld qword [d5]
    RECORD
    fstp dword [di]
    add di, 4

    ; 11: FSTP m32
    fninit
    fld dword [c3]
    TSON
    fstp dword [di]
    add di, 4
    RECORD

    ; 12: FST m64
    fninit
    fld dword [c2]
    TSON
    fst qword [tmp8]
    RECORD
    fstp st0
    mov eax, [tmp8]
    mov [di], eax
    mov eax, [tmp8 + 4]
    mov [di + 4], eax
    add di, 8

    ; 13: FSTP m80
    fninit
    fld dword [c1]
    TSON
    fstp tword [tmp10]
    RECORD
    mov eax, [tmp10 + 4]
    mov [di], eax
    movzx eax, word [tmp10 + 8]
    mov [di + 4], eax
    add di, 8

    ; 14: MOV CR0, EAX sets TS, then FCHS
    fninit
    fld dword [c2]
    mov eax, cr0
    or al, 8
    mov cr0, eax
    fchs
    RECORD
    fstp dword [di]
    add di, 4

    ; 15: LMSW sets EM, then FCHS
    fninit
    fld dword [c2]
    smsw ax
    or al, 4
    lmsw ax
    fchs
    RECORD
    fstp dword [di]
    add di, 4

    ; 16: the FPU busy, FADD ST(0), ST(1)
    fninit
    fld dword [c1]
    fld dword [c7]
    fdiv st0, st0               ; 1 1
    TSON
    fadd st0, st1               ; 2 1
    RECORD
    fstp dword [di]
    fstp dword [di + 4]
    add di, 8

    ; 17: the FPU busy, FNSTSW AX
    fninit
    fld dword [c7]
    fdiv st0, st0
    TSON
    fnstsw ax                   ; 3800h
    and eax, 0x0000FFFF
    mov [di], eax
    add di, 4
    RECORD
    fstp st0

    ; 18: the FPU busy, FADD m32
    fninit
    fld dword [c7]
    fdiv st0, st0               ; 1
    TSON
    fadd dword [c4]             ; 5
    RECORD
    fstp dword [di]
    add di, 4

    ; 19: the FPU busy, FSTP m32
    fninit
    fld dword [c3]
    fld dword [c7]
    fdiv st0, st0               ; 1 3
    TSON
    fstp dword [di]             ; 1
    add di, 4
    RECORD
    fstp dword [di]             ; 3
    add di, 4

    ; the comparison
    mov si, res
    mov bx, expect
    mov cx, (expect_end - expect) / 4
.c:
    mov eax, [si]
    cmp eax, [bx]
    jne fail
    add si, 4
    add bx, 4
    loop .c
    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

fail:
    mov dx, DATA_PORT
    mov ax, si
    sub ax, res
    shr ax, 2
    out dx, ax
    mov ax, [si]
    out dx, ax
    mov ax, [si + 2]
    out dx, ax
    mov ax, [bx]
    out dx, ax
    mov ax, [bx + 2]
    out dx, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

; #NM: EM and TS off, the trap counted, back to the x87 instruction
nm7:
    push ax
    smsw ax
    and al, 0xF3
    lmsw ax
    pop ax
    inc word [cs:nmcnt]
    iret

align 4
c1      dd 1.0
c2      dd 2.0
c3      dd 3.0
c4      dd 4.0
c7      dd 7.0
d5      dq 5.0
tmp8    dq 0
tmp10   times 10 db 0
        dw 0
cwbuf   dw 0
cwbuf2  dw 0
nmcnt   dw 0
        dw 0
expect  dd 1, -2.0                      ; 1
        dd 2, 3.0, 1.0                  ; 2
        dd 3, 1.0, 2.0                  ; 3
        dd 4, 3.0, 4.0, 3.0             ; 4
        dd 0x3800, 5                    ; 5
        dd 6, 0x037F                    ; 6
        dd 7, 0x0F7F                    ; 7
        dd 8, 4.0                       ; 8
        dd 9, 7.0                       ; 9
        dd 10, 5.0                      ; 10
        dd 3.0, 11                      ; 11
        dd 12, 0x00000000, 0x40000000   ; 12
        dd 13, 0x80000000, 0x3FFF       ; 13
        dd 14, -2.0                     ; 14
        dd 15, -2.0                     ; 15
        dd 16, 2.0, 1.0                 ; 16
        dd 0x3800, 17                   ; 17
        dd 18, 5.0                      ; 18
        dd 1.0, 19, 3.0                 ; 19
expect_end:
res     times 48 dd 0x55555555
