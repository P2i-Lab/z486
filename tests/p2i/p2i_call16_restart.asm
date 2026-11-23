; P2i Lab: restart address of the instruction that follows a 16-bit near CALL.
; A 16-bit CALL rel redirects the front end in its first cycle while its microcode still
; pushes the return address and writes EIP in its last word; the callee's first instruction
; can issue on that last word. If it faults, the saved IP must be the callee's address, not
; the address after the CALL. Each callee starts with a 2-byte faulting instruction (DIV by
; zero: #DE, or UD2: #UD); the handler checks the saved IP and skips the instruction.
; Also: a POP whose value is used right after a CALL (the CALL must not cancel the read of
; the instruction before it). Real mode. Status port E0 = 01 pass, FF fail (BX = step).

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

start:
    cli
    cld
    mov bx, cs
    mov ds, bx
    mov es, bx
    mov ss, bx
    mov sp, 0x7F0
    xor bx, bx
    mov fs, bx
    mov word [fs:0*4], handler
    mov [fs:0*4 + 2], cs
    mov word [fs:6*4], handler
    mov [fs:6*4 + 2], cs

    xor cx, cx                  ; divisor 0
    mov ax, 0x1234
    xor dx, dx

    mov bx, 1
    mov word [expect], f1
    call f1                     ; E8, callee starts with DIV CX
    mov bx, 2
    mov word [expect], f2
    call f2                     ; callee starts with UD2
    mov bx, 3
    mov word [expect], f3
    mov si, f3
    call si                     ; FF /2 register
    mov bx, 4
    mov word [expect], f4
    call [fp4]                  ; FF /2 memory
    mov bx, 5
    mov word [expect], f1
    push ax                     ; stack traffic right before the CALL
    pop di
    call f1
    mov bx, 6
    cmp word [count], 5
    jne fail
    cmp word [bad], 0
    jne fail

    ; a POP right before a CALL: the popped value must arrive
    mov bx, 7
    mov cx, 8
again:
    sub sp, 0x40                ; a cold cache line for each turn: the pop's read waits
    push word 0x5A5A
    mov [scratch], si           ; a store between the push and the pop
    pop di
    call f5                     ; f5 uses DI
    cmp ax, 0x5A5A
    jne fail
    mov di, 0
    loop again
    add sp, 8 * 0x40

    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

fail:
    mov ax, bx
    mov dx, DATA_PORT
    out dx, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

f1: div cx                      ; F7 F1: #DE
    ret
f2: ud2                         ; 0F 0B: #UD
    ret
f3: div cl                      ; F6 F1: #DE
    ret
f4: div cx
    ret
f5: mov ax, di
    ret

handler:                        ; stack: IP, CS, FLAGS
    push bp
    mov bp, sp
    push ax
    mov ax, [bp + 2]            ; the saved IP
    cmp ax, [cs:expect]
    je h_ok
    inc word [cs:bad]
h_ok:
    inc word [cs:count]
    add word [bp + 2], 2        ; skip the 2-byte faulting instruction
    pop ax
    pop bp
    iret

align 2
expect:  dw 0
count:   dw 0
bad:     dw 0
scratch: dw 0
fp4:     dw f4
times 0x800 - ($ - $$) db 0
