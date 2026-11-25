; P2i Lab: one instruction (or a few) per rule of the 486 pacer (pace486.sv), real mode.
; The program only has to run to the end (status port E0 = 01). The check is on the pacer's
; statistics (+pace_stats): pace_rules_check.py compares the 486 clocks charged per opcode
; with the counts worked out by hand from the Intel486 manual (Table 10.1, 10.2 and the
; Interrupt Clock Counts Table). Setup instructions use opcodes that are not checked.

BITS 16
org 0

STATUS_PORT equ 0xE0
SRC  equ 0x600
DST  equ 0x640
MEM1 equ 0x680
MEM2 equ 0x684

start:
    cli
    mov bx, cs
    mov ds, bx
    mov es, bx
    mov ss, bx
    mov sp, 0x7F0
    xor bx, bx
    mov fs, bx
    mov bx, int40
    mov [fs:0x40*4], bx
    mov [fs:0x40*4 + 2], cs

    ; ---- Jcc: taken 3, not taken 1
    xor dx, dx                  ; ZF = 1
    jz  t1                      ; 74: 3
t1: jnz t2                      ; 75: 1
t2:
    ; ---- LOOP: 7 + 7 + 6
    mov cx, 3
l1: loop l1                     ; E2: 20
    ; ---- JCXZ: taken 8, not taken 5
    jcxz t3                     ; E3: 8
t3: mov cx, 1
    jcxz t4                     ; E3: 5
t4:
    ; ---- SETcc register: true 4, false 3
    xor dx, dx                  ; ZF = 1
    setz dl                     ; 0F 94: 4
    setnz dh                    ; 0F 95: 3

    ; ---- CMPXCHG memory: equal 7, not equal 10
    mov bx, 7
    mov [MEM1], bx
    mov ax, 7
    mov dx, 9
    cmpxchg [MEM1], dx          ; 0F B1 mem: 7
    mov ax, 1
    cmpxchg [MEM1], dx          ; 0F B1 mem: 10

    ; ---- MUL r/m16: 10 + max(bit length of the multiplier, 3); 13 for 0
    mov ax, 3
    xor bx, bx
    mul bx                      ; F7 /4: 13
    mov bx, 1
    mul bx                      ; 13
    mov ax, 3
    mov bx, 0x00FF
    mul bx                      ; 18
    mov ax, 3
    mov bx, 0xFFFF
    mul bx                      ; 26
    ; ---- IMUL r/m16: negative multiplier: at least 5
    mov ax, 3
    mov bx, 0xFFFF
    imul bx                     ; F7 /5: 15
    mov ax, 3
    mov bx, 0x7FFF
    imul bx                     ; 25
    ; ---- IMUL r16, r/m16: the multiplier is r/m
    mov cx, 0x1234
    mov dx, 3
    imul cx, dx                 ; 0F AF: 13
    ; ---- IMUL r16, r/m16, imm8: the multiplier is the immediate
    mov dx, 2
    imul cx, dx, 100            ; 6B: 17
    ; ---- MUL m16
    mov bx, 0x0100
    mov [MEM2], bx
    mov ax, 3
    mul word [MEM2]             ; F7 /4 mem: 19

    ; ---- BSF r16: 6 for 0, else 8 + 4(byte + 1) + 3(nibble + 1) + 3(bit + 1)
    xor bx, bx
    bsf ax, bx                  ; 0F BC: 6
    mov bx, 0x0001
    bsf ax, bx                  ; 18
    mov bx, 0x8000
    bsf ax, bx                  ; 34
    ; ---- BSR r16: 6 for 0, else 7 + 3(16 - n)
    xor bx, bx
    bsr ax, bx                  ; 0F BD: 6
    mov bx, 0x0001
    bsr ax, bx                  ; 55
    mov bx, 0x8000
    bsr ax, bx                  ; 10
    ; ---- BSF m16: +1
    bsf ax, [MEM2]              ; 0F BC mem: 23

    ; ---- ENTER: 14, 17, 17 + 3L; LEAVE 5
    mov bp, sp
    enter 4, 0                  ; C8: 14
    leave                       ; C9: 5
    enter 4, 1                  ; 17
    leave
    enter 4, 3                  ; 26
    leave

    ; ---- RCL by CL: 8 within the operand length, else 9 + 7 * (count / length)
    mov bx, 0x1234
    mov cl, 4
    rcl bx, cl                  ; D3 /2: 8
    mov cl, 20
    rcl bx, cl                  ; 16
    rcl bl, cl                  ; D2 /2: 23
    rcl bx, 3                   ; C1 /2: 8

    ; ---- strings
    cld
    mov si, SRC
    mov di, DST
    mov cx, 5
    rep movsb                   ; A4: 12 + 3 * 5 = 27
    mov cx, 0
    rep movsb                   ; 5
    movsb                       ; 7
    mov di, DST
    mov ax, 0x5A5A
    mov cx, 4
    rep stosw                   ; AB: 7 + 4 * 4 = 23
    ; SRC: 11 22 33 44 55, DST+16: 11 22 99 ...
    mov si, SRC + 16
    mov bx, 0x2211
    mov [si], bx
    mov bx, 0x4433
    mov [si + 2], bx
    mov di, DST + 16
    mov bx, 0x2211
    mov [di], bx
    mov bx, 0x4499
    mov [di + 2], bx
    mov cx, 5
    repe cmpsb                  ; A6: 7 + 7 * 3 = 28 (stops at the third byte)
    mov di, DST + 16
    mov al, 0x22
    mov cx, 6
    repne scasb                 ; AE: 7 + 5 * 2 = 17 (found at the second byte)
    mov si, SRC
    mov cx, 2
    rep lodsb                   ; AC: 7 + 4 * 2 = 15

    ; ---- INT n and IRET, real mode: 4 + 26, 15
    int 0x40                    ; CD: 30

    ; ---- I/O, real mode
    in  al, 0x50                ; E4: 14
    out 0x50, al                ; E6: 16
    mov dx, 0x50
    in  al, dx                  ; EC: 14
    out dx, al                  ; EE: 16

    ; ---- DIV: 16 byte, 24 word, 40 dword; IDIV word 27
    mov ax, 100
    mov bl, 7
    div bl                      ; F6 /6: 16
    xor dx, dx
    mov ax, 1000
    mov bx, 7
    div bx                      ; F7 /6: 24
    xor edx, edx
    mov eax, 100000
    mov ebx, 7
    div ebx                     ; F7 /6: 40 + 1 (prefix)
    xor dx, dx
    mov ax, 1000
    mov bx, 0xFFF9
    idiv bx                     ; F7 /7: 27

    ; ---- prefix, index register, displacement with immediate: +1 each
    mov bx, SRC
    xor si, si
    mov ax, [bx + si]           ; 8B mem /0: 1 + 1 (index) + 1 (SI written just before)
    es mov ax, [bx]             ; 8B mem /0: 1 + 1 (prefix)
    mov word [bx + 4], 0x1234   ; C7 mem /0: 1 + 1 (displacement and immediate)
    add word [bx + si + 4], 0x1234  ; 81 mem /0: 3 + 1 + 1

    ; ---- assumption 4: a register of the address is the destination register of the
    ; instruction before: +1; pushes and pops one after the other are not affected
    mov bx, SRC
    mov cl, [bx]                ; 8A mem /1: 1 + 1 (BX written by the MOV before)
    cmp bx, 0
    mov ch, [bx]                ; 8A mem /5: 1 (CMP has no destination register)
    mov bp, sp
    mov dl, [bp + 0]            ; 8A mem /2: 1 + 1 (BP written by the MOV before)
    mov sp, bp
    push dx                     ; 52: 1 + 1 (the MOV before names the stack pointer)
    pop dx                      ; 5A: 1 (a pop right after a push)

    ; ---- assumption 2: an operand that crosses a doubleword boundary: +3
    mov bx, SRC
    nop
    mov dx, [bx + 3]            ; 8B mem /2: 1 + 3 (a word at offset 3)
    nop
    mov si, [bx + 1]            ; 8B mem /6: 1 (a word at offset 1 stays in its doubleword)
    nop
    mov edi, [bx + 0x12]        ; 8B mem /7: 1 + 1 (prefix) + 3 (a dword at offset 2)
    nop
    mov edi, [bx + 0x14]        ; 8B mem /7: 1 + 1 (aligned)

    mov al, 0x01
    out STATUS_PORT, al         ; (the statistics are written as this one issues)
    hlt

int40:
    iret                        ; CF: 15

times SRC - ($ - $$) db 0
    db 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88
times 0x800 - ($ - $$) db 0
