; p2i_umov_rm.asm - P2i Lab, lot r5: UMOV (0F 10 / 11 / 12 / 13), the 386 / 486 undocumented
; moves (Intel removed them from the Pentium, where they raise #UD; CPU identification programs use
; them to tell a 486 from a Pentium). Outside an in-circuit emulator they behave as MOV r/m8, r8 /
; MOV r/m, r / MOV r8, r/m8 / MOV r, r/m. z486 decodes them as those MOVs; its port-B read-mask
; prediction (hardwired_control.sv pb_read_mask, upstream 50ea1f5) has no source read for them, so
; a UMOV right after a write of its source register may read the old value (z486's own check
; "pb_read_mask misses a GPR read: entry 003 opcode 13" stops the simulation there).
; Cases: the source register written by the instruction right before the UMOV (and, as controls,
; with two NOPs between), the four forms, 8 / 16 / 32-bit, register and memory operands. Port E4:
; per case the case number and the destination's value (32-bit cases: two words), then the
; expected value; at the end the error count. Status E0: 01 when every value matches.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov ss, ax
    mov sp, 0xFF00
    mov word [errs], 0

; R16 case, write, umov bytes, result register, expected
%macro R16 5
    xor cx, cx
    mov dx, 0x5A5A
    %2
    db %3
    mov [res], %4
    mov word [exp], %5
    mov word [cno], %1
    call report16
%endmacro
; the same with two NOPs between the write and the UMOV (no hazard)
%macro R16N 5
    xor cx, cx
    mov dx, 0x5A5A
    %2
    nop
    nop
    db %3
    mov [res], %4
    mov word [exp], %5
    mov word [cno], %1
    call report16
%endmacro

    ; 0F 13 /r  UMOV r16, r/m16 (mod 11): CX <- BP
    R16  1,  {mov bp, 0x1234},  {0x0F, 0x13, 0xCD},  cx, 0x1234
    R16N 2,  {mov bp, 0x2345},  {0x0F, 0x13, 0xCD},  cx, 0x2345
    ; 0F 11 /r  UMOV r/m16, r16 (mod 11): CX <- AX
    R16  3,  {mov ax, 0x5678},  {0x0F, 0x11, 0xC1},  cx, 0x5678
    R16N 4,  {mov ax, 0x6789},  {0x0F, 0x11, 0xC1},  cx, 0x6789
    ; 0F 10 /r  UMOV r/m8, r8 (mod 11): CL <- BL
    R16  5,  {mov bl, 0x9A},    {0x0F, 0x10, 0xD9},  cx, 0x009A
    ; 0F 12 /r  UMOV r8, r/m8 (mod 11): CL <- DL (DH stays 5Ah: DX = 5ABC)
    R16  6,  {mov dl, 0xBC},    {0x0F, 0x12, 0xCA},  cx, 0x00BC
    ; 0F 13 /r with a 32-bit operand: ECX <- EBP (the low word here, the high word in case 8)
    R16  7,  {mov ebp, 0x11223344}, {0x66, 0x0F, 0x13, 0xCD}, cx, 0x3344
    shr ecx, 16
    mov [res], cx
    mov word [exp], 0x1122
    mov word [cno], 8
    call report16
    ; memory forms: UMOV [BX], AX then UMOV CX, [BX]
    mov bx, buf
    mov word [buf], 0
    mov ax, 0x4321
    db 0x0F, 0x11, 0x07                    ; UMOV [BX], AX right after the write of AX
    mov ax, [buf]
    mov [res], ax
    mov word [exp], 0x4321
    mov word [cno], 9
    call report16
    R16  10, {mov word [buf], 0x7654}, {0x0F, 0x13, 0x0F}, cx, 0x7654

    mov ax, [errs]
    mov dx, DATA_PORT
    out dx, ax
    mov al, 0x01
    cmp word [errs], 0
    je .ok
    mov al, 0xFF
.ok:
    out STATUS_PORT, al
    hlt
    jmp $

report16:
    push ax
    push dx
    mov dx, DATA_PORT
    mov ax, [cno]
    out dx, ax
    mov ax, [res]
    out dx, ax
    mov ax, [exp]
    out dx, ax
    mov ax, [res]
    cmp ax, [exp]
    je .ok
    inc word [errs]
.ok:
    pop dx
    pop ax
    ret

align 2
errs: dw 0
res:  dw 0
exp:  dw 0
cno:  dw 0
buf:  dw 0
