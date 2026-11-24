; P2i Lab: restart address of the instruction that follows a 16-bit near CALL.
; A 16-bit CALL rel redirects the front end in its first cycle while its microcode still
; pushes the return address and writes EIP in its last word; the callee's first instruction
; can issue on that last word. If it faults, the saved IP must be the callee's address, not
; the address after the CALL. Each callee starts with a 2-byte faulting instruction (DIV by
; zero: #DE, UD2: #UD, or a word store at offset FFFFh: #GP - that last one is a hardwired
; store, the kind of instruction that issues on the CALL's last word); the handler checks
; the saved IP and skips the instruction. (A word LOAD at FFFFh is not used: on z486 it
; does not fault, with or without this change.)
; Also: a load from a cold cache line, or a POP, right before a CALL: the CALL's early
; redirect flushes the pipeline and must not cancel the read of the instruction before it.
; Real mode. Status port E0 = 01 pass, FF fail (BX = step).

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
    mov word [fs:13*4], handler
    mov [fs:13*4 + 2], cs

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
    mov word [expect], f7
    mov si, 0xFFFF
    call f7                     ; callee starts with a hardwired store that faults
    mov bx, 7
    nop
    call f7                     ; the same, the CALL behind a one-cycle instruction
    mov bx, 8
    push ax
    pop di
    call f7                     ; and behind a POP
    mov bx, 9
    cmp word [count], 8
    jne fail
    cmp word [bad], 0
    jne fail

    ; a POP right before a CALL: the popped value must arrive
    mov bx, 10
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

    ; a load from a cold cache line right before a CALL: the loaded value must arrive
    mov bx, 11
    mov si, cold
    mov cx, 16
cold_l:
    mov di, [si]
    call f5
    cmp ax, 0x5A5A
    jne fail
    xor di, di
    add si, 0x40
    loop cold_l
    mov bx, 12
    mov si, cold + 0x400        ; the same with the load's result used by the callee's POP
    mov cx, 16
cold_l2:
    push word [si]
    call f8
    cmp ax, 0x5A5A
    jne fail
    xor ax, ax
    add si, 0x40
    loop cold_l2

    ; a POP through the microcode (POP SP is never a direct load) whose read comes from a
    ; cold cache line, right before a CALL: this is the case the early redirect once broke
    mov bx, 13
    mov bp, sp
    mov si, cold2
    mov cx, 16
cold_l3:
    mov sp, si
    pop sp                      ; SP = [SI] = SI + 20h
    call f9                     ; AX = SP inside the callee
    lea dx, [si + 0x20 - 2]
    cmp ax, dx
    jne fail3
    add si, 0x40
    loop cold_l3
    mov sp, bp

    ; the same with POP r16 where it takes the microcode path: the stack pointer within 16
    ; bytes of the start of the stack segment (sixteen stack segments, each on a cold line)
    mov bx, 14
    mov bp, sp
    mov dx, ss
    mov si, cs
    add si, (cold3 - $$) >> 4
    mov cx, 16
cold_l4:
    mov ss, si
    mov sp, 2
    pop di
    call f5
    cmp ax, 0x5A5A
    jne fail4
    xor di, di
    add si, 4
    loop cold_l4
    mov ss, dx
    mov sp, bp

    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

fail4:
    mov ss, dx
fail3:
    mov sp, bp
fail:
    mov ax, bx                  ; the step, then the fault count and the bad saved IPs
    mov dx, DATA_PORT
    out dx, ax
    mov ax, [cs:count]
    out dx, ax
    mov ax, [cs:bad]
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
f7: mov [si], ax                ; 89 04: #GP, the word at FFFFh crosses the segment limit
    ret
f9: mov ax, sp
    ret
f8: pop dx                      ; the return address
    pop ax                      ; the argument
    push dx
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
times 0x1000 - ($ - $$) db 0
cold:    times 0x400 dw 0x5A5A
cold2:
%assign i 0
%rep 16
         dw cold2 + 0x40 * i + 0x20
         times 0x3E db 0
%assign i i + 1
%endrep
times 0x2000 - ($ - $$) db 0
cold3:   times 0x200 dw 0x5A5A
