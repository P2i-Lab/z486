; P2i Lab: kernels for bus486 (the 486 board model of the pacer). Each p2i_bus_*.asm sets
; KERNEL and includes this file: a short setup, the kernel, then the status port. The total
; cycles of a program at a pacer rate, with and without +bus_off, give the board's waits
; for that kernel (the setup is the same in both runs).

BITS 16
org 0

STATUS_PORT equ 0xE0
BUF_SEG     equ 0x3000              ; data at 30000h (the bench loads the code at 10000h)
VGA_SEG     equ 0xB800              ; text video memory (z486 routes it around its L1)

start:
    cli
    mov ax, 0x2000                  ; the stack at 2FFF0h, away from the code and the data
    mov ss, ax
    mov sp, 0xFFF0
    mov ax, BUF_SEG
    mov ds, ax
    mov es, ax
    xor ax, ax
    xor bx, bx
    xor si, si
    xor di, di
    cld

%if KERNEL == 1
    ; REP STOSW: 1024 words
    mov cx, 1024
    rep stosw
%elif KERNEL == 2
    ; a loop of 4 word stores (the loop's code stays in the cache): 512 stores
    mov cx, 128
.l2:
    mov [di], ax
    mov [di + 2], ax
    mov [di + 4], ax
    mov [di + 6], ax
    add di, 8
    dec cx
    jnz .l2
%elif KERNEL == 3
    ; 4 KB of straight-line code run once: 2048 two-byte one-clock instructions
    %rep 2048
    add ax, bx
    %endrep
%elif KERNEL == 4
    ; 4 KB of NOPs run once
    times 4096 nop
%elif KERNEL == 5
    ; 1024 loads, one per 16-byte line of 16 KB (each misses a cold cache)
    mov cx, 1024
.l5:
    mov ax, [si]
    add si, 16
    dec cx
    jnz .l5
%elif KERNEL == 6
    ; the screen to a buffer and back (320 bytes each way), as TOPBENCH's VidMem test
    push ds
    mov ax, VGA_SEG
    mov ds, ax
    xor si, si
    xor di, di
    mov cx, 160
    rep movsw                       ; 160 word reads of the video memory
    pop ds
    mov ax, VGA_SEG
    mov es, ax
    xor si, si
    xor di, di
    mov cx, 160
    rep movsw                       ; 160 word writes to the video memory
%endif

    mov al, 0x01
    out STATUS_PORT, al
    hlt

times 0x3000 - ($ - $$) db 0
