; P2i Lab: FLDCW that waits in the x87 queue behind a long instruction, and what stands right behind it. Real mode, CR0.NE = 1 (an x87 error enters vector 16).
; Part 1 (cwla): the FLDCW unmasks an error whose flag is set: the next x87 instruction must enter vector 16 before it runs. Part 2 (cwq): FNSTCW stores the new control word.
; For the x87 of our cores (X87_IMPL=fpu64). z486's own x87 (X87_IMPL=z486) does not pass part 1, with or without our changes.
; Status port E0: 01 pass, FF fail.

BITS 16
org 0

STATUS_PORT equ 0xE0
STATUS_PASS equ 0x01
STATUS_FAIL equ 0xFF

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x700
    push es
    xor ax, ax
    mov es, ax
    mov word [es:16 * 4], fpu_fault
    mov ax, cs
    mov word [es:16 * 4 + 2], ax
    pop es
    mov eax, cr0
    or eax, 0x20                             ; NE
    mov cr0, eax

    ; Part 1 (cwla): FLDCW unmasks ZE, whose flag is set, while it waits in the x87 queue
    ; behind FSQRT. The FLD m32 right after it must enter vector 16 before it runs, as on a
    ; 486: no direct path may take it behind that FLDCW (+p2i_cwla_break fails here).
    fninit
    fldz
    fld1
    fdiv st0, st1                            ; ZE masked: the flag only
    fld dword [real_2_0]
    fsqrt                                    ; long: the FLDCW waits in the queue
    mov byte [fault_seen], 0
    fldcw word [unmask_divide_by_zero]       ; ZE unmasked, its flag set: ES once it runs
    fld dword [real_2_0]                     ; vector 16 here (the handler: FNCLEX, IRET)
    cmp byte [fault_seen], 1
    jne fail

    ; Part 2 (cwq): FNSTCW right behind an FLDCW that waits in the x87 queue behind FSQRT,
    ; and right behind FNINIT, stores the new control word (+p2i_cwq_break fails here).
    fninit
    fld dword [real_2_0]
    fsqrt                                    ; long: the FLDCW waits in the queue
    fldcw word [round_down]
    fnstcw word [result16]
    cmp word [result16], 0x077f
    jne fail
    fld dword [real_2_0]
    fsqrt
    fninit
    fnstcw word [result16]
    cmp word [result16], 0x037f
    jne fail

    fninit

pass:
    mov al, STATUS_PASS
    jmp report

fail:
    mov al, STATUS_FAIL

report:
    mov dx, STATUS_PORT
    out dx, al
    hlt
    jmp $

fpu_fault:
    inc byte [cs:fault_seen]
    fnclex
    iret

align 8
real_2_0:      dd 0x40000000
result16:      dw 0
round_down:    dw 0x077f
unmask_divide_by_zero: dw 0x037b
fault_seen:    db 0
