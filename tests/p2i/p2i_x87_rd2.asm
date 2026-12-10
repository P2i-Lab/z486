; P2i Lab (R26 rd2, the Fast core): a register arithmetic or compare form that reads as ST(i) a
; register that the instruction just before it changed: written by it (FADD ST(1),ST then
; FMUL ST,ST(1)), moved by its pop (FADDP ST(2),ST then FMUL ST,ST(1)), renamed by it (FXCH ST(2)
; then FSUB ST,ST(2)), moved by its push (FLD m32 then FADD ST,ST(2)), and a compare (FADD ST(1),ST
; then FCOM ST(1)). Each pair runs with 0 to 6 NOPs between its two instructions, once behind an
; FDIV that keeps the FPU busy (the second instruction then queues and is taken in the last state
; of the first: the write of the first lands in its take cycle or in the next one) and once with
; the FPU idle. Every value is exact (no rounding), so the expected stack is known. Every
; exception is masked (FNINIT).
; Status port E0: 01 pass, FF fail (port E4 then: the index of the first wrong double word, its
; value, low word first, then the expected value).

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

%macro PAD 1
  %rep %1
    nop
  %endrep
%endmacro

; ST = 1 x y with x = [%1], y = 7: behind an FDIV (%2 = 1, the FPU busy) or at once (%2 = 0)
%macro SETUP 2
    fninit
    fld dword [c7]
    fld dword [%1]
    fld dword [c3]              ; 3 x 7
  %if %2
    fdiv st0, st0               ; 1 x 7 (the FPU busy)
  %else
    fstp st0
    fld1                        ; 1 x 7
  %endif
%endmacro

; A: the write: FADD ST(1),ST then FMUL ST,ST(1)        -> 3 3 7
%macro CASE_A 2
    SETUP c2, %2                ; 1 2 7
    fadd st1, st0               ; 1 3 7
    PAD %1
    fmul st0, st1               ; 3 3 7
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    add di, 12
%endmacro

; B: the pop: FADDP ST(2),ST then FMUL ST,ST(1)          -> 16 8
%macro CASE_B 2
    SETUP c2, %2                ; 1 2 7
    faddp st2, st0              ; 2 8
    PAD %1
    fmul st0, st1               ; 16 8
    fstp dword [di]
    fstp dword [di + 4]
    add di, 8
%endmacro

; C: the renaming: FXCH ST(2) then FSUB ST,ST(2)           -> 6 2 1
%macro CASE_C 2
    SETUP c2, %2                ; 1 2 7
    fxch st2                    ; 7 2 1
    PAD %1
    fsub st0, st2               ; 6 2 1
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    add di, 12
%endmacro

; D: the push: FLD m32 then FADD ST,ST(2)                -> 6 1 2 7
%macro CASE_D 2
    SETUP c2, %2                ; 1 2 7
    fld dword [c4]              ; 4 1 2 7
    PAD %1
    fadd st0, st2               ; 6 1 2 7
    fstp dword [di]
    fstp dword [di + 4]
    fstp dword [di + 8]
    fstp dword [di + 12]
    add di, 16
%endmacro

; E: the compare: FADD ST(1),ST then FCOM ST(1)          -> C0 (1 < 1.5), 1 1.5 7
%macro CASE_E 2
    SETUP c05, %2               ; 1 0.5 7
    fadd st1, st0               ; 1 1.5 7
    PAD %1
    fcom st1                    ; 1 < 1.5: C0 (a stale 0.5: none)
    fnstsw ax
    and ax, 0x4700              ; C3 C2 C1 C0
    mov [di], ax
    mov word [di + 2], 0
    fstp dword [di + 4]
    fstp dword [di + 8]
    fstp dword [di + 12]
    add di, 16
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7F0
    mov di, res

%assign BUSY 1
%rep 2
  %assign K 0
  %rep 7
    CASE_A K, BUSY
    CASE_B K, BUSY
    CASE_C K, BUSY
    CASE_D K, BUSY
    CASE_E K, BUSY
    %assign K K + 1
  %endrep
  %assign BUSY BUSY - 1
%endrep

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

align 4
c05     dd 0.5
c2      dd 2.0
c3      dd 3.0
c4      dd 4.0
c7      dd 7.0
expect:
%rep 14
        dd 3.0, 3.0, 7.0                ; A
        dd 16.0, 8.0                    ; B
        dd 6.0, 2.0, 1.0                ; C
        dd 6.0, 1.0, 2.0, 7.0           ; D
        dd 0x00000100, 1.0, 1.5, 7.0    ; E
%endrep
expect_end:
res     times 240 dd 0x55555555
