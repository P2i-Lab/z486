; P2i Lab: a CALL rel with a 32-bit operand size right behind a POP that takes the microcode
; path and whose read misses the cache. The CALL redirects the fetch at its first word; the
; flush of that redirect cancels pending reads, so the redirect must wait until that word
; executes (z486.sv: early_call_redirect, uc_exec). In the unmodified core the POP's value
; never arrives: the register keeps a stale value (16 wrong values out of 16).
; Real mode; sixteen stack segments, each on a cold cache line, stack pointer 2 (a POP there
; takes the microcode path in every build).
; Port E4: the number of wrong values. Status E0 = 01 when it is 0, else FF.
BITS 16
org 0
    cli
    cld
    mov bx, cs
    mov ds, bx
    mov es, bx
    mov ss, bx
    mov esp, 0x7F0
    xor bx, bx                  ; wrong values
    mov bp, sp
    mov dx, ss
    mov si, cs
    add si, (cold3 - $$) >> 4
    mov cx, 16
l:  mov ss, si
    mov sp, 2
    pop di
    call dword f5
    cmp ax, 0x5A5A
    je ok
    inc bx
ok: xor di, di
    add si, 4
    loop l
    mov ss, dx
    mov sp, bp
    mov ax, bx
    mov dx, 0xE4
    out dx, ax
    mov al, 0x01
    cmp bx, 0
    je done
    mov al, 0xFF
done:
    out 0xE0, al
    hlt
f5: mov ax, di
    o32 ret
times 0x2000 - ($ - $$) db 0
cold3:   times 0x200 dw 0x5A5A
