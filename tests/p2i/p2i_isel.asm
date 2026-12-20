; p2i_isel.asm - P2i Lab: a POP or a near RET whose stack pointer is close to an end of its 64 KB segment (real mode), right behind an
; instruction that keeps the data cache or the load pipeline busy: a load that hits, one that misses, a store, two stores, an addition to
; memory, a POP, a CALL. Such a POP goes through the microcode, not as a direct load (z486.sv, ss16_room_esp): whether it may issue is
; another question than for a direct load ("P2i Lab (issel)", check "VIPT ISSUE READY").
; Port E4: for each case SP and CX, AX and DX after it. Status port E0: 01 pass, F1 a wrong SP.
BITS 16
org 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
STK         equ 0x2000
start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov ss, ax
    mov sp, 0xFF00
    mov ax, STK
    mov es, ax
    mov di, 0                            ; the two ends of the stack: each word its own offset + 5A00h
.f1:
    mov ax, di
    add ax, 0x5A00
    mov [es:di], ax
    add di, 2
    cmp di, 0x40
    jb .f1
    mov di, 0xFFC0
.f2:
    mov ax, di
    xor ax, 0x1234
    mov [es:di], ax
    add di, 2
    jnz .f2
    mov word [cold], 0x8000
    mov word [rounds], 2
round:
round:
; SP 0000, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0000
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0x0004
    call near check
; SP 0000, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0000
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0x0004
    call near check
; SP 0000, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0000
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0x0004
    call near check
; SP 0000, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0000
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0x0004
    call near check
; SP 0000, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0000
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0x0004
    call near check
; SP 0000, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0000
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0x0004
    call near check
; SP 0000, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0000
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0x0004
    call near check
; SP 0000, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0000
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0x0004
    call near check
; SP 0000, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0000
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0x0004
    call near check
; SP 0000, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0000
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0x0004
    call near check
; SP 0000, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0000
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0x0004
    call near check
; SP 0000, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0000
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0x0002
    call near check
; SP 0000, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0000
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0x0004
    call near check
; SP 0002, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0002
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0x0006
    call near check
; SP 0002, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0002
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0x0006
    call near check
; SP 0002, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0002
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0x0006
    call near check
; SP 0002, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0002
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0x0006
    call near check
; SP 0002, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0002
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0x0006
    call near check
; SP 0002, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0002
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0x0006
    call near check
; SP 0002, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0002
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0x0006
    call near check
; SP 0002, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0002
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0x0006
    call near check
; SP 0002, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0002
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0x0006
    call near check
; SP 0002, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0002
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0x0006
    call near check
; SP 0002, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0002
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0x0006
    call near check
; SP 0002, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0002
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0x0004
    call near check
; SP 0002, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0002
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0x0006
    call near check
; SP 0004, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0004
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0x0008
    call near check
; SP 0004, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0004
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0x0008
    call near check
; SP 0004, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0004
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0x0008
    call near check
; SP 0004, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0004
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0x0008
    call near check
; SP 0004, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0004
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0x0008
    call near check
; SP 0004, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0004
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0x0008
    call near check
; SP 0004, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0004
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0x0008
    call near check
; SP 0004, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0004
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0x0008
    call near check
; SP 0004, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0004
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0x0008
    call near check
; SP 0004, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0004
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0x0008
    call near check
; SP 0004, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0004
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0x0008
    call near check
; SP 0004, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0004
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0x0006
    call near check
; SP 0004, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0004
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0x0008
    call near check
; SP 0006, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0006
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0x000A
    call near check
; SP 0006, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0006
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0x000A
    call near check
; SP 0006, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0006
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0x000A
    call near check
; SP 0006, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0006
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0x000A
    call near check
; SP 0006, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0006
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0x000A
    call near check
; SP 0006, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0006
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0x000A
    call near check
; SP 0006, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0006
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0x000A
    call near check
; SP 0006, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0006
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0x000A
    call near check
; SP 0006, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0006
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0x000A
    call near check
; SP 0006, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0006
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0x000A
    call near check
; SP 0006, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0006
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0x000A
    call near check
; SP 0006, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0006
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0x0008
    call near check
; SP 0006, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0006
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0x000A
    call near check
; SP 0008, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0008
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0x000C
    call near check
; SP 0008, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0008
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0x000C
    call near check
; SP 0008, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0008
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0x000C
    call near check
; SP 0008, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0008
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0x000C
    call near check
; SP 0008, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0008
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0x000C
    call near check
; SP 0008, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0008
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0x000C
    call near check
; SP 0008, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0008
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0x000C
    call near check
; SP 0008, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0008
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0x000C
    call near check
; SP 0008, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0008
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0x000C
    call near check
; SP 0008, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0008
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0x000C
    call near check
; SP 0008, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0008
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0x000C
    call near check
; SP 0008, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0008
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0x000A
    call near check
; SP 0008, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0008
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0x000C
    call near check
; SP 000A, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000A
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0x000E
    call near check
; SP 000A, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000A
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0x000E
    call near check
; SP 000A, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000A
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0x000E
    call near check
; SP 000A, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000A
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0x000E
    call near check
; SP 000A, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000A
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0x000E
    call near check
; SP 000A, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000A
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0x000E
    call near check
; SP 000A, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000A
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0x000E
    call near check
; SP 000A, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000A
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0x000E
    call near check
; SP 000A, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000A
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0x000E
    call near check
; SP 000A, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000A
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0x000E
    call near check
; SP 000A, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000A
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0x000E
    call near check
; SP 000A, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000A
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0x000C
    call near check
; SP 000A, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000A
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0x000E
    call near check
; SP 000C, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000C
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0x0010
    call near check
; SP 000C, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000C
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0x0010
    call near check
; SP 000C, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000C
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0x0010
    call near check
; SP 000C, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000C
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0x0010
    call near check
; SP 000C, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000C
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0x0010
    call near check
; SP 000C, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000C
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0x0010
    call near check
; SP 000C, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000C
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0x0010
    call near check
; SP 000C, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000C
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0x0010
    call near check
; SP 000C, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000C
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0x0010
    call near check
; SP 000C, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000C
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0x0010
    call near check
; SP 000C, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000C
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0x0010
    call near check
; SP 000C, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000C
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0x000E
    call near check
; SP 000C, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000C
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0x0010
    call near check
; SP 000E, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000E
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0x0012
    call near check
; SP 000E, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000E
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0x0012
    call near check
; SP 000E, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000E
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0x0012
    call near check
; SP 000E, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000E
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0x0012
    call near check
; SP 000E, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000E
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0x0012
    call near check
; SP 000E, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000E
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0x0012
    call near check
; SP 000E, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000E
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0x0012
    call near check
; SP 000E, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000E
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0x0012
    call near check
; SP 000E, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000E
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0x0012
    call near check
; SP 000E, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000E
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0x0012
    call near check
; SP 000E, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000E
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0x0012
    call near check
; SP 000E, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000E
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0x0010
    call near check
; SP 000E, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x000E
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0x0012
    call near check
; SP 0010, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0010
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0x0014
    call near check
; SP 0010, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0010
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0x0014
    call near check
; SP 0010, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0010
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0x0014
    call near check
; SP 0010, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0010
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0x0014
    call near check
; SP 0010, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0010
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0x0014
    call near check
; SP 0010, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0010
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0x0014
    call near check
; SP 0010, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0010
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0x0014
    call near check
; SP 0010, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0010
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0x0014
    call near check
; SP 0010, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0010
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0x0014
    call near check
; SP 0010, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0010
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0x0014
    call near check
; SP 0010, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0010
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0x0014
    call near check
; SP 0010, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0010
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0x0012
    call near check
; SP 0010, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0010
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0x0014
    call near check
; SP 0012, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0012
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0x0016
    call near check
; SP 0012, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0012
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0x0016
    call near check
; SP 0012, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0012
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0x0016
    call near check
; SP 0012, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0012
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0x0016
    call near check
; SP 0012, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0012
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0x0016
    call near check
; SP 0012, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0012
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0x0016
    call near check
; SP 0012, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0012
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0x0016
    call near check
; SP 0012, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0012
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0x0016
    call near check
; SP 0012, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0012
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0x0016
    call near check
; SP 0012, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0012
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0x0016
    call near check
; SP 0012, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0012
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0x0016
    call near check
; SP 0012, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0012
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0x0014
    call near check
; SP 0012, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0x0012
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0x0016
    call near check
; SP FFE0, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFE0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0xFFE4
    call near check
; SP FFE0, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFE0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0xFFE4
    call near check
; SP FFE0, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFE0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0xFFE4
    call near check
; SP FFE0, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFE0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0xFFE4
    call near check
; SP FFE0, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFE0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0xFFE4
    call near check
; SP FFE0, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFE0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0xFFE4
    call near check
; SP FFE0, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFE0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0xFFE4
    call near check
; SP FFE0, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFE0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0xFFE4
    call near check
; SP FFE0, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFE0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0xFFE4
    call near check
; SP FFE0, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFE0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0xFFE4
    call near check
; SP FFE0, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFE0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0xFFE4
    call near check
; SP FFE0, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFE0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0xFFE2
    call near check
; SP FFE0, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFE0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0xFFE4
    call near check
; SP FFEC, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0xFFF0
    call near check
; SP FFEC, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0xFFF0
    call near check
; SP FFEC, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0xFFF0
    call near check
; SP FFEC, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0xFFF0
    call near check
; SP FFEC, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0xFFF0
    call near check
; SP FFEC, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0xFFF0
    call near check
; SP FFEC, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0xFFF0
    call near check
; SP FFEC, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0xFFF0
    call near check
; SP FFEC, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0xFFF0
    call near check
; SP FFEC, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0xFFF0
    call near check
; SP FFEC, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0xFFF0
    call near check
; SP FFEC, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0xFFEE
    call near check
; SP FFEC, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0xFFF0
    call near check
; SP FFEE, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0xFFF2
    call near check
; SP FFEE, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0xFFF2
    call near check
; SP FFEE, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0xFFF2
    call near check
; SP FFEE, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0xFFF2
    call near check
; SP FFEE, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0xFFF2
    call near check
; SP FFEE, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0xFFF2
    call near check
; SP FFEE, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0xFFF2
    call near check
; SP FFEE, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0xFFF2
    call near check
; SP FFEE, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0xFFF2
    call near check
; SP FFEE, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0xFFF2
    call near check
; SP FFEE, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0xFFF2
    call near check
; SP FFEE, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0xFFF0
    call near check
; SP FFEE, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFEE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0xFFF2
    call near check
; SP FFF0, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0xFFF4
    call near check
; SP FFF0, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0xFFF4
    call near check
; SP FFF0, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0xFFF4
    call near check
; SP FFF0, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0xFFF4
    call near check
; SP FFF0, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0xFFF4
    call near check
; SP FFF0, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0xFFF4
    call near check
; SP FFF0, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0xFFF4
    call near check
; SP FFF0, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0xFFF4
    call near check
; SP FFF0, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0xFFF4
    call near check
; SP FFF0, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0xFFF4
    call near check
; SP FFF0, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0xFFF4
    call near check
; SP FFF0, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0xFFF2
    call near check
; SP FFF0, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF0
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0xFFF4
    call near check
; SP FFF2, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF2
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0xFFF6
    call near check
; SP FFF2, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF2
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0xFFF6
    call near check
; SP FFF2, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF2
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0xFFF6
    call near check
; SP FFF2, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF2
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0xFFF6
    call near check
; SP FFF2, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF2
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0xFFF6
    call near check
; SP FFF2, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF2
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0xFFF6
    call near check
; SP FFF2, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF2
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0xFFF6
    call near check
; SP FFF2, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF2
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0xFFF6
    call near check
; SP FFF2, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF2
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0xFFF6
    call near check
; SP FFF2, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF2
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0xFFF6
    call near check
; SP FFF2, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF2
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0xFFF6
    call near check
; SP FFF2, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF2
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0xFFF4
    call near check
; SP FFF2, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF2
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0xFFF6
    call near check
; SP FFF4, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF4
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0xFFF8
    call near check
; SP FFF4, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF4
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0xFFF8
    call near check
; SP FFF4, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF4
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0xFFF8
    call near check
; SP FFF4, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF4
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0xFFF8
    call near check
; SP FFF4, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF4
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0xFFF8
    call near check
; SP FFF4, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF4
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0xFFF8
    call near check
; SP FFF4, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF4
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0xFFF8
    call near check
; SP FFF4, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF4
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0xFFF8
    call near check
; SP FFF4, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF4
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0xFFF8
    call near check
; SP FFF4, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF4
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0xFFF8
    call near check
; SP FFF4, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF4
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0xFFF8
    call near check
; SP FFF4, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF4
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0xFFF6
    call near check
; SP FFF4, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF4
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0xFFF8
    call near check
; SP FFF6, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF6
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0xFFFA
    call near check
; SP FFF6, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF6
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0xFFFA
    call near check
; SP FFF6, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF6
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0xFFFA
    call near check
; SP FFF6, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF6
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0xFFFA
    call near check
; SP FFF6, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF6
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0xFFFA
    call near check
; SP FFF6, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF6
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0xFFFA
    call near check
; SP FFF6, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF6
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0xFFFA
    call near check
; SP FFF6, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF6
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0xFFFA
    call near check
; SP FFF6, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF6
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0xFFFA
    call near check
; SP FFF6, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF6
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0xFFFA
    call near check
; SP FFF6, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF6
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0xFFFA
    call near check
; SP FFF6, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF6
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0xFFF8
    call near check
; SP FFF6, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF6
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0xFFFA
    call near check
; SP FFF8, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF8
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0xFFFC
    call near check
; SP FFF8, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF8
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0xFFFC
    call near check
; SP FFF8, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF8
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0xFFFC
    call near check
; SP FFF8, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF8
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0xFFFC
    call near check
; SP FFF8, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF8
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0xFFFC
    call near check
; SP FFF8, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF8
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0xFFFC
    call near check
; SP FFF8, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF8
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0xFFFC
    call near check
; SP FFF8, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF8
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0xFFFC
    call near check
; SP FFF8, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF8
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0xFFFC
    call near check
; SP FFF8, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF8
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0xFFFC
    call near check
; SP FFF8, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF8
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0xFFFC
    call near check
; SP FFF8, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF8
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0xFFFA
    call near check
; SP FFF8, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFF8
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0xFFFC
    call near check
; SP FFFA, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFA
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0xFFFE
    call near check
; SP FFFA, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFA
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0xFFFE
    call near check
; SP FFFA, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFA
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0xFFFE
    call near check
; SP FFFA, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFA
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0xFFFE
    call near check
; SP FFFA, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFA
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0xFFFE
    call near check
; SP FFFA, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFA
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0xFFFE
    call near check
; SP FFFA, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFA
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0xFFFE
    call near check
; SP FFFA, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFA
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0xFFFE
    call near check
; SP FFFA, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFA
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0xFFFE
    call near check
; SP FFFA, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFA
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0xFFFE
    call near check
; SP FFFA, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFA
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0xFFFE
    call near check
; SP FFFA, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFA
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0xFFFC
    call near check
; SP FFFA, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFA
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0xFFFE
    call near check
; SP FFFC, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0x0000
    call near check
; SP FFFC, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0x0000
    call near check
; SP FFFC, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0x0000
    call near check
; SP FFFC, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0x0000
    call near check
; SP FFFC, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0x0000
    call near check
; SP FFFC, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0x0000
    call near check
; SP FFFC, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0x0000
    call near check
; SP FFFC, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0x0000
    call near check
; SP FFFC, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0x0000
    call near check
; SP FFFC, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0x0000
    call near check
; SP FFFC, sequence 11
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    pop dword [bx]
    mov cx, [bx]
    mov dx, [bx + 2]
    mov bp, 0x0000
    call near check
; SP FFFC, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0xFFFE
    call near check
; SP FFFC, sequence 13
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFC
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop ecx
    mov ax, cx
    shr ecx, 16
    mov bp, 0x0000
    call near check
; SP FFFE, sequence 1
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop cx
    pop dx
    mov bp, 0x0002
    call near check
; SP FFFE, sequence 2
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    pop cx
    pop dx
    mov bp, 0x0002
    call near check
; SP FFFE, sequence 3
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    mov [bx + 2], dx
    pop cx
    inc cx
    pop dx
    mov bp, 0x0002
    call near check
; SP FFFE, sequence 4
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add [bx], ax
    pop cx
    pop dx
    mov bp, 0x0002
    call near check
; SP FFFE, sequence 5
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    pop cx
    pop dx
    mov bp, 0x0002
    call near check
; SP FFFE, sequence 6
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    inc ax
    pop cx
    push cx
    pop dx
    pop ax
    mov bp, 0x0002
    call near check
; SP FFFE, sequence 7
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    add ax, [bx + 2]
    mov [bx + 4], ax
    pop cx
    mov [bx + 6], cx
    pop dx
    mov bp, 0x0002
    call near check
; SP FFFE, sequence 8
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    add ax, [si + 4]
    pop cx
    mov ax, [bx]
    pop dx
    mov bp, 0x0002
    call near check
; SP FFFE, sequence 9
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov [bx], ax
    call near leaf
    pop cx
    pop dx
    mov bp, 0x0002
    call near check
; SP FFFE, sequence 10
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [si]
    call near leaf
    pop cx
    pop dx
    mov bp, 0x0002
    call near check
; SP FFFE, sequence 12
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, 0xFFFE
    mov ax, 0x7777
    mov dx, 0x2222
    mov cx, 0x3333
    mov bx, var
    mov si, [cold]
    nop
    nop
    nop
    mov ax, [bx]
    pop bx
    mov cx, bx
    mov bp, 0x0000
    call near check
    dec word [rounds]
    jnz near round
    mov al, 1
    out STATUS_PORT, al
    hlt
fail:
    mov al, 0xF1
    out STATUS_PORT, al
    hlt
leaf:
    ret
check:                                   ; BP = the SP expected before this CALL; the return address is taken from the test's own stack
    mov [res_ax], ax
    mov [res_cx], cx
    mov [res_dx], dx
    mov bx, sp
    mov ax, [ss:bx]
    mov [ret_ip], ax
    add bx, 2
    mov ax, cs
    mov ss, ax
    mov sp, [save_sp]
    cmp bx, bp
    jne near fail
    add word [cold], 16
    mov ax, bx
    out DATA_PORT, ax
    mov ax, [res_cx]
    out DATA_PORT, ax
    mov ax, [res_ax]
    out DATA_PORT, ax
    mov ax, [res_dx]
    out DATA_PORT, ax
    jmp word [ret_ip]
align 4
var:     dw 0x1111, 0x2221, 0x3331, 0x4441, 0x5551
save_sp: dw 0
res_ax:  dw 0
res_cx:  dw 0
res_dx:  dw 0
ret_ip:  dw 0
cold:    dw 0
rounds:  dw 0
