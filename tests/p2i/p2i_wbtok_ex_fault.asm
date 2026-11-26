; P2i Lab: a direct load that hits the L1 in its own EX cycle while that cycle raises a fault
; other than the segment #GP: the load's own code-segment limit fault. Real mode, limit FFFFh.
;   case 1  MOV CX, [BX+2] at FFFEh (8B 4F 02, its last byte at 10000h), reached by a JMP:
;           #GP with IP FFFEh pushed, CX unchanged
;   case 2  the same load reached by falling through NOPs from FFF8h: the same #GP
; Before each case MOV DX, [BX+2] reads the same word, so the line is in the L1 and the crossing
; load's probe hits; that warm-up is the last direct load before the crossing one, so the
; write-back payload it left (destination DX) differs from the crossing load's (destination CX).
; Directed test for edit_b5_wbtok.py (timing study 5, lt5-5, check "P2I WBTOK MISMATCH"): the good
; core does not take the EX-hit branch in the fault cycle (old: !any_fault; new: !wb_fault);
; BAD=6 takes it, and check (4) (the WB payload) fires on the next edge.
; Status port E0: 01 pass, F1 wrong IP pushed, F2 CX changed, F5 no fault, FE unexpected #GP.

BITS 16
org 0

STATUS_PORT equ 0xE0
SENTINEL    equ 0x5555
DATA_VALUE  equ 0xA5C3

start:
    cli
    mov ax, cs
    mov ds, ax
    mov ss, ax
    mov sp, 0x700
    xor ax, ax
    mov es, ax
    mov word [es:13*4], gp_handler
    mov [es:13*4 + 2], cs
    mov bx, data_word - 2
    mov si, 1
    times 16 nop                ; let the vector stores drain
    mov dx, [bx + 2]            ; warm the data line (direct load, destination DX)
    times 8 nop
    mov cx, SENTINEL
    jmp 0xFFFE                  ; case 1

case2:
    mov si, 2
    mov dx, [bx + 2]            ; the line again; the last direct load writes DX
    times 8 nop
    mov cx, SENTINEL
    jmp 0xFFF8                  ; case 2: NOPs from FFF8h, then the load at FFFEh

gp_handler:
    mov bp, sp
    mov ax, [bp]                ; pushed IP
    mov dx, [bp + 2]            ; pushed CS
    add sp, 6
    mov di, cs
    cmp dx, di
    jne unexpected
    cmp ax, 0xFFFE
    jne fail1
    cmp cx, SENTINEL
    jne fail2
    cmp si, 1
    jne .not1
    jmp case2
.not1:
    cmp si, 2
    jne unexpected
    mov al, 1
    out STATUS_PORT, al
    hlt

fail1:
    mov al, 0xf1
    jmp report
fail2:
    mov al, 0xf2
    jmp report
unexpected:
    mov al, 0xfe
report:
    out STATUS_PORT, al
    hlt

align 4
data_word:
    dw DATA_VALUE, 0

times 0xFFFE - ($ - $$) db 0x90
    db 0x8B, 0x4F, 0x02         ; FFFE: MOV CX, [BX+2] (its last byte at 10000h)
    mov al, 0xf5                ; 10001: reached only without the fault
    out STATUS_PORT, al
    hlt
