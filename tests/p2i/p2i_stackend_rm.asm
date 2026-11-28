; p2i_stackend_rm.asm - P2i Lab: stack pops at the end of a 64 KB stack segment in real mode, as
; the real CPU does them. SingleStepTests 80386 real-mode data (each case's registers, IVT and RAM
; checked): a word read across SS:FFFFh (SP = FFFFh) raises #SS, interrupt 12, with SP unchanged
; and the instruction's IP pushed (POP 58.MOO[73], 5B.MOO[66]; POPF 9D.MOO[102]; RET C3.MOO[42];
; RETF CB.MOO[27]; RETF imm16 CA.MOO[19]; POP FS 0FA1.MOO[135]); a pop whose words each fit
; wraps SP past FFFFh to 0000h without a fault (POP 58.MOO[33]; RETF CB.MOO[12]: IP from FFFEh,
; CS from 0000h, SP 0002h; IRET CF.MOO[0]: SP FFFCh to 0002h; POPA 61.MOO[24]: SP FFFEh to
; 000Eh). The PRM's real-address mode rule "Interrupt 13 if any part of the operand would lie
; outside of the effective address space from 0 to 0FFFFH" holds for each word, with interrupt 12
; for a stack access. Handlers for interrupts 12 and 13 record which one comes, the pushed IP and
; the SP at entry; the stack is SS = 2000h.
; Cases (E4: case, vector (0 none, 12, 13), pushed IP - the instruction's IP (0 when it is the
; instruction), SP after, AX, then the expected vector / IP delta / SP / AX; a mismatch counts;
; after a fault AX is not judged):
;   1 POP AX,   SP = FFFFh (word at FFFF-10000h)   expect 12, delta 0, SP FFFFh
;   2 POP AX,   SP = FFFEh                          expect no fault, SP 0000h, AX = [FFFE]
;   3 POP EAX,  SP = FFFEh (one dword across FFFFh) expect 12, delta 0, SP FFFEh (the data has no
;                                                   32-bit pop: the rule of the word cases)
;   4 RETF,     SP = FFFEh (IP at FFFE, CS at 0000) expect no fault, SP 0002h
;   5 POP AX,   SP = FFFDh                          expect no fault, SP FFFFh, AX = [FFFD]
;   6 RETF,     SP = FFFFh                          expect 12, delta 0, SP FFFFh
;   7 IRET,     SP = FFFCh (IP, CS, FLAGS at FFFC, FFFE, 0000)   expect no fault, SP 0002h
;   8 POPA,     SP = FFFEh (DI at FFFE, the rest at 0000-000D)   expect no fault, SP 000Eh,
;                                                                AX = [000C]
; Status E0: 01 when every case matches.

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
    mov word [errs], 0
    xor ax, ax
    mov es, ax
    mov word [es:12 * 4], int12
    mov [es:12 * 4 + 2], cs
    mov word [es:13 * 4], int13
    mov [es:13 * 4 + 2], cs
    mov ax, STK
    mov es, ax

%macro PCASE 4                          ; case, initial SP, the instruction, its expectation label
    mov word [vec], 0
    mov word [fip], 0xDEAD
    mov word [resume], %%after
    mov [save_sp], sp
    mov ax, STK
    mov ss, ax
    mov sp, %2
    mov ax, 0x7777
%%at:
    %3
    mov bx, sp                           ; no fault: SP after the instruction
    jmp %%done
%%after:                                 ; from a fault handler or a landing: BX = SP
%%done:
    mov cx, ax
    mov ax, cs
    mov ss, ax
    mov sp, [save_sp]
    mov ax, [fip]
    cmp word [vec], 0
    je %%nf
    sub ax, %%at                         ; pushed IP - the instruction's IP
%%nf:
    mov [fdelta], ax
    mov [spafter], bx
    mov [axv], cx
    mov dx, %1
    mov si, %4
    call report
%endmacro

    ; the stack bytes are written again before each case that reads them: the frame of an earlier
    ; case's interrupt 12 (FLAGS, CS, IP below its SP) overwrites FFF9-FFFEh
    call fill
    PCASE 1, 0xFFFF, {pop ax}, exp1
    call fill
    PCASE 2, 0xFFFE, {pop ax}, exp2
    call fill
    PCASE 3, 0xFFFE, {pop eax}, exp3
    ; the RETF returns to retf_landing in this segment (IP at FFFE, CS at 0000)
    mov word [es:0xFFFE], retf_landing
    mov [es:0x0000], cs
    PCASE 4, 0xFFFE, {retf}, exp4
    call fill
    PCASE 5, 0xFFFD, {pop ax}, exp5
    PCASE 6, 0xFFFF, {retf}, exp6
    ; the IRET frame: IP, CS, FLAGS (IF, TF and DF clear) across the segment end
    mov word [es:0xFFFC], retf_landing
    mov [es:0xFFFE], cs
    mov word [es:0x0000], 0x0002
    PCASE 7, 0xFFFC, {iret}, exp7
    ; the POPA words: DI at FFFE, then SI, BP, (SP, skipped), BX, DX, CX, AX at 0000-000D
    mov word [es:0xFFFE], 0x1D1D
    mov word [es:0x0000], 0x2E2E
    mov word [es:0x0002], 0x3F3F
    mov word [es:0x0004], 0x4040
    mov word [es:0x0006], 0x5151
    mov word [es:0x0008], 0x6262
    mov word [es:0x000A], 0x7373
    mov word [es:0x000C], 0x4D5E
    PCASE 8, 0xFFFE, {popa}, exp8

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

; the stack's last bytes and its first ones (ES = the stack segment)
fill:
    mov word [es:0xFFFE], 0x1F2E
    mov byte [es:0xFFFD], 0x3C
    mov word [es:0x0000], 0x5A6B
    ret

; cases 4 and 7 without a fault: BX = the SP the RETF / IRET left, back to the case
retf_landing:
    mov bx, sp
    jmp near [cs:resume]

; interrupt 12 / 13 in real mode: [SP] = IP, [SP+2] = CS, [SP+4] = FLAGS. BX = the SP the
; instruction left (the SP at entry + 6), then back to the case
int12:
    mov word [cs:vec], 12
    jmp short fault_common
int13:
    mov word [cs:vec], 13
fault_common:
    push bp
    mov bp, sp
    mov bx, [bp + 2]
    mov [cs:fip], bx
    lea bx, [bp + 8]                     ; SP before the frame was pushed
    pop bp
    jmp near [cs:resume]

; DX = case, SI = {vector, delta, SP, AX}
report:
    mov ax, dx
    mov dx, DATA_PORT
    out dx, ax
    mov ax, [vec]
    out dx, ax
    mov ax, [fdelta]
    out dx, ax
    mov ax, [spafter]
    out dx, ax
    mov ax, [axv]
    out dx, ax
    mov cx, 4
.e: lodsw
    out dx, ax
    loop .e
    sub si, 8
    mov ax, [vec]
    cmp ax, [si]
    jne .bad
    cmp word [si], 0
    je .nf
    mov ax, [fdelta]
    cmp ax, [si + 2]
    jne .bad
.nf:
    mov ax, [spafter]
    cmp ax, [si + 4]
    jne .bad
    cmp word [si], 0
    jne .ok                              ; after a fault AX is not judged
    mov ax, [axv]
    cmp ax, [si + 6]
    jne .bad
.ok:
    ret
.bad:
    inc word [errs]
    ret

align 2
errs:    dw 0
vec:     dw 0
fip:     dw 0
fdelta:  dw 0
spafter: dw 0
axv:     dw 0
save_sp: dw 0
resume:  dw 0
;         vector delta SP      AX
exp1:    dw 12,  0,    0xFFFF, 0
exp2:    dw 0,   0,    0x0000, 0x1F2E
exp3:    dw 12,  0,    0xFFFE, 0
exp4:    dw 0,   0,    0x0002, 0x7777
exp5:    dw 0,   0,    0xFFFF, 0x2E3C
exp6:    dw 12,  0,    0xFFFF, 0
exp7:    dw 0,   0,    0x0002, 0x7777
exp8:    dw 0,   0,    0x000E, 0x4D5E
