; p2i_x87_boot.asm: x87 check that boots from the hard disk image in the whole-system
; simulator of z486_MiSTer (BIOS -> this boot sector -> stage 2). Real mode, BIOS services
; only. Prints one '.' per passing check, 'Fnn:<result bytes>' per failing one, then
; " FAILS=nn END".
bits 16
org 0x7C00

start:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00
    sti
    mov ax, 0x0208              ; read 8 sectors
    mov cx, 0x0002              ; cylinder 0, sector 2
    mov dh, 0                   ; head 0, DL = boot drive
    mov bx, 0x7E00
    int 0x13
    jc .lderr
    jmp stage2
.lderr:
    mov al, 'L'
    call putc
.stop:
    hlt
    jmp .stop

putc:                           ; AL
    push ax
    push bx
    mov ah, 0x0E
    mov bx, 0x0007
    int 0x10
    pop bx
    pop ax
    ret

puthex8:                        ; AL
    push ax
    push ax
    shr al, 4
    call nib
    pop ax
    and al, 0x0F
    call nib
    pop ax
    ret
nib:
    cmp al, 10
    jb .d
    add al, 7
.d: add al, '0'
    call putc
    ret

puts:                           ; SI, zero-terminated
    lodsb
    or al, al
    jz .e
    call putc
    jmp puts
.e: ret

cmpres:                         ; SI expected, CX count, DL check number; result at res
    push cx
    mov di, res
    cld
    repe cmpsb
    pop cx
    je .ok
    mov al, 'F'
    call putc
    mov al, dl
    call puthex8
    mov al, ':'
    call putc
    mov di, res
.dump:
    mov al, [di]
    call puthex8
    inc di
    loop .dump
    mov al, ' '
    call putc
    inc byte [fails]
    ret
.ok:
    mov al, '.'
    call putc
    ret

times 510-($-$$) db 0
dw 0xAA55

; ------------------------------------------------------------------------------------------
%macro CHECK 3                  ; number, expected, byte count
    mov si, %2
    mov cx, %3
    mov dl, %1
    call cmpres
%endmacro

stage2:
    mov si, banner
    call puts

    ; 00: the BIOS equipment word reports a coprocessor (bit 1)
    int 0x11
    push ax
    mov al, ah
    call puthex8
    pop ax
    call puthex8
    push ax
    mov al, ' '
    call putc
    pop ax
    and al, 0x02
    mov [res], al
    CHECK 0x00, e_equip, 1

    ; 01: FNINIT, status and control words
    fninit
    mov word [res], 0xFFFF
    mov word [res+2], 0xFFFF
    fnstsw [res]
    fnstcw [res+2]
    CHECK 0x01, e_init, 4

    ; 02: 1 + 1, integer store
    fld1
    fld1
    faddp st1
    fistp word [res]
    CHECK 0x02, e_two, 2

    ; 03: 1 / 3, single operand from memory, double store
    fld1
    fld dword [f3]
    fdivp st1
    fstp qword [res]
    CHECK 0x03, e_third, 8

    ; 04: square root of 2
    fld qword [d2]
    fsqrt
    fstp qword [res]
    CHECK 0x04, e_sqrt2, 8

    ; 05: 4 * atan(1) = pi, extended store
    fld1
    fld1
    fpatan
    fmul dword [f4]
    fstp tword [res]
    CHECK 0x05, e_pi, 10

    ; 06: FLDPI
    fldpi
    fstp tword [res]
    CHECK 0x06, e_pi, 10

    ; 07: sin(1)
    fld1
    fsin
    fstp qword [res]
    CHECK 0x07, e_sin1, 8

    ; 08: packed decimal store
    fild dword [i12345678]
    fbstp tword [res]
    CHECK 0x08, e_bcd, 10

    ; 09, 0A: FNSAVE / FRSTOR keep the stack
    fld1
    fldpi
    fnsave [savebuf]
    frstor [savebuf]
    fstp tword [res]
    CHECK 0x09, e_pi, 10
    fistp word [res]
    CHECK 0x0A, e_one, 2

    ; 0B: masked divide by zero: infinity, ZE flag, TOP = 7 after the pop
    fninit
    fld1
    fldz
    fdivp st1
    fnstsw [res]
    fstp qword [res+2]
    CHECK 0x0B, e_divz, 10

    ; 0C: log2(8) = 3
    fninit
    fld1
    fld qword [d8]
    fyl2x
    fistp word [res]
    CHECK 0x0C, e_three, 2

    ; 0D: 64-bit integer load and store
    fild qword [q1]
    fistp qword [res]
    CHECK 0x0D, q1, 8

    ; 0E: packed decimal load
    fbld tword [e_bcd]
    fistp dword [res]
    CHECK 0x0E, i12345678, 4

    ; 0F: unmasked divide by zero: the error comes through IRQ13 (INT 75h), once
    cli
    mov word [0x75*4], irq13
    mov word [0x75*4+2], 0
    sti
    fninit
    mov word [res], 0x037B      ; ZE unmasked
    fldcw [res]
    fld1
    fldz
    fdivp st1
    fwait
    mov cx, 0xFFFF
.w: cmp byte [irqcnt], 0
    jne .got
    loop .w
.got:
    mov al, [irqcnt]
    mov [res], al
    fninit
    CHECK 0x0F, e_one, 1

    ; 10: the x87 still computes after the error path
    fld qword [d2]
    fsqrt
    fstp qword [res]
    CHECK 0x10, e_sqrt2, 8

    mov si, tail
    call puts
    mov al, [fails]
    call puthex8
    mov si, tail2
    call puts
.stop:
    hlt
    jmp .stop

irq13:
    push ax
    xor al, al
    out 0xF0, al
    mov al, 0x20
    out 0xA0, al
    out 0x20, al
    fnclex
    inc byte [irqcnt]
    pop ax
    iret

banner  db "P2I X87 ", 0
tail    db " FAILS=", 0
tail2   db " END", 0
fails   db 0
irqcnt  db 0

f3      dd 3.0
f4      dd 4.0
d2      dq 2.0
d8      dq 8.0
i12345678 dd 12345678
q1      dq 0x123456789ABCDEF0

e_equip db 0x02
e_init  db 0x00, 0x00, 0x7F, 0x03
e_two   db 0x02, 0x00
e_one   db 0x01, 0x00
e_three db 0x03, 0x00
e_third dq 0x3FD5555555555555
e_sqrt2 dq 0x3FF6A09E667F3BCD
e_sin1  dq 0x3FEAED548F090CEE
e_pi    dq 0xC90FDAA22168C235
        dw 0x4000
e_bcd   db 0x78, 0x56, 0x34, 0x12, 0, 0, 0, 0, 0, 0
e_divz  db 0x04, 0x38
        dq 0x7FF0000000000000

res     times 16 db 0
savebuf times 108 db 0

times 512*9-($-$$) db 0
