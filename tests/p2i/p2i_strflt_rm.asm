; p2i_strflt_rm.asm - P2i Lab: LOCK on instructions that do not take it, and REP string
; instructions stopped by a fault after some iterations, in real mode.
; (1) LOCK with anything but a memory-destination ADD / ADC / AND / BTC / BTR / BTS / CMPXCHG /
;     DEC / INC / NEG / NOT / OR / SBB / SUB / XOR / XADD / XCHG raises #UD (interrupt 6) with the
;     instruction's first byte pushed, nothing executed (SingleStepTests 80386 real-mode data:
;     669C.MOO[30] LOCK PUSHFD, 67A7.MOO[295] LOCK REPE CS: a32 CMPSW, 6766A7.MOO[295] the same
;     CMPSD, all interrupt 6).
; (2) A REP string instruction whose iteration's operand lies past offset FFFFh (32-bit addresses
;     in real mode) raises interrupt 13 with the instruction's first byte pushed, after the
;     iterations before it: ECX, ESI and EDI count those iterations only (67AA.MOO[221] REPNE
;     STOSB with EDI FFFFh, ECX 3Fh: one byte stored, ECX 3Eh, EDI 10000h; 67AE.MOO[253] the same
;     with SCASB).
; (3) REPNE STOSB / STOSW behave as REP STOSB / STOSW (the Z flag ends only CMPS and SCAS), also
;     when an interrupt stops them part way: INTR after a delay swept over the instruction; the
;     restart stores exactly the elements left (ECX counts the done ones), never past the buffer.
; Per case of (1) and (2) (port E4): the case number, the vector taken (0 none, 6, 13), the pushed
; IP minus the case's instruction (0), CX, the low and high words of EDI, the low and high words
; of ESI, then the seven expected values. Per variant of (3): 30xh, the runs, the runs interrupted
; part way (more than 0 required), the runs with a wrong result (0 required). A mismatch counts;
; status E0: 01 when every case matches.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
SIG_PORT    equ 0xE8                ; 1: raise INTR after the delay of port ECh
SIGDLY_PORT equ 0xEC                ; INTR delay in cycles
SEGX        equ 0x3000              ; DS = ES of the cases

; STRINTR id, prefix byte, opcode byte, element count, element size: section (3), one variant
%macro STRINTR 5
    mov word [sw_runs], 0
    mov word [sw_mid], 0
    mov word [sw_bad], 0
    mov word [sw_d], 2
%%run:
    mov ax, SEGX                    ; ES:0400-047F := 00, the sentinel 0480-048F := EE
    mov es, ax
    cld
    mov di, 0x0400
    mov cx, 0x80
    xor al, al
    rep stosb
    mov cx, 0x10
    mov al, 0xEE
    rep stosb
    mov word [sw_icx], 0xFFFF
    mov word [sw_iip], 0
    mov ax, [sw_d]
    out SIGDLY_PORT, ax
    mov al, 1
    out SIG_PORT, al                ; INTR after sw_d cycles
    mov di, 0x0400
    mov ecx, %4
    mov eax, 0x5A5A5A5A
    sti
    nop                             ; the STI shadow ends here
%%insn:
    db %2, %3
    mov si, 80                      ; a late interrupt still comes before CLI
%%wait:
    dec si
    jnz %%wait
    cli
    inc word [sw_runs]
    ; the interrupt took the instruction part way: its own IP pushed, 0 < CX < count
    cmp word [sw_iip], %%insn
    jne %%chk
    cmp word [sw_icx], 0
    je %%chk
    cmp word [sw_icx], %4
    jae %%chk
    inc word [sw_mid]
%%chk:
    ; CX = 0, DI = 0400h + count * size, the stored bytes 5Ah, the next byte untouched (00)
    cmp cx, 0
    jne %%bad
    cmp di, 0x0400 + %4 * %5
    jne %%bad
    mov si, 0x0400
    mov bx, %4 * %5
%%cmp:
    cmp byte [es:si], 0x5A
    jne %%bad
    inc si
    dec bx
    jnz %%cmp
    cmp byte [es:si], 0
    jne %%bad
    jmp short %%next
%%bad:
    inc word [sw_bad]
%%next:
    add word [sw_d], 3
    cmp word [sw_d], 140
    jbe %%run
    mov dx, DATA_PORT
    mov ax, %1
    out dx, ax
    mov ax, [sw_runs]
    out dx, ax
    mov ax, [sw_mid]
    out dx, ax
    mov ax, [sw_bad]
    out dx, ax
    cmp word [sw_mid], 0
    je %%fail
    cmp word [sw_bad], 0
    je %%ok
%%fail:
    inc word [errs]
%%ok:
%endmacro

; CASE_BEGIN n, vector, CX, EDI, ESI expected; then the setup and the instruction at label fN,
; then CASE_END n
%macro CASE_BEGIN 5
    mov word [cno], %1
    mov word [vec], 0
    mov word [fip], 0xDEAD
    mov word [resume], case_end_%1
    mov word [insn_at], f%1
    mov word [e_vec], %2
    mov word [e_cx], %3
    mov dword [e_di], %4
    mov dword [e_si], %5
    mov ax, SEGX
    mov ds, ax
    mov es, ax
    mov ecx, 0x3F
    mov edi, 0x0100
    mov esi, 0x0200
    mov al, 0x12
    mov bl, 0x34
    cld
%endmacro
%macro CASE_END 1
case_end_%1:
    mov [cs:r_cx], cx
    mov [cs:r_di], edi
    mov [cs:r_si], esi
    mov ax, cs
    mov ds, ax
    mov ss, ax
    mov sp, 0x7F00
    call report
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov ss, ax
    mov sp, 0x7F00
    xor ax, ax
    mov es, ax
    mov word [es:6 * 4], int6
    mov [es:6 * 4 + 2], cs
    mov word [es:13 * 4], int13
    mov [es:13 * 4 + 2], cs
    mov word [es:0x20 * 4], int20
    mov [es:0x20 * 4 + 2], cs
    mov word [errs], 0

    ; (1) LOCK where it is not allowed: #UD, nothing executed
    CASE_BEGIN 1, 6, 0x3F, 0x0100, 0x0200
f1: db 0xF0, 0xA6                        ; LOCK CMPSB
    CASE_END 1
    CASE_BEGIN 2, 6, 0x3F, 0x0100, 0x0200
f2: db 0xF0, 0xF3, 0xA6                  ; LOCK REPE CMPSB
    CASE_END 2
    CASE_BEGIN 3, 6, 0x3F, 0x0100, 0x0200
f3: db 0xF0, 0x2E, 0xA6                  ; LOCK CS: CMPSB
    CASE_END 3
    CASE_BEGIN 4, 6, 0x3F, 0x0100, 0x0200
f4: db 0xF0, 0x67, 0xA6                  ; LOCK a32 CMPSB
    CASE_END 4
    CASE_BEGIN 5, 6, 0x3F, 0x0100, 0x0200
f5: db 0xF0, 0xF3, 0x2E, 0x67, 0xA7      ; LOCK REPE CS: a32 CMPSW (67A7.MOO[295])
    CASE_END 5
    CASE_BEGIN 6, 6, 0x3F, 0x0100, 0x0200
f6: db 0xF0, 0xF3, 0x2E, 0x67, 0x66, 0xA7 ; LOCK REPE CS: a32 CMPSD (6766A7.MOO[295])
    CASE_END 6
    CASE_BEGIN 7, 6, 0x3F, 0x0100, 0x0200
f7: db 0xF3, 0xF0, 0xA6                  ; REPE LOCK CMPSB
    CASE_END 7
    CASE_BEGIN 8, 6, 0x3F, 0x0100, 0x0200
f8: db 0xF0, 0xA4                        ; LOCK MOVSB
    CASE_END 8
    CASE_BEGIN 9, 6, 0x3F, 0x0100, 0x0200
f9: db 0xF0, 0xAA                        ; LOCK STOSB
    CASE_END 9
    CASE_BEGIN 10, 6, 0x3F, 0x0100, 0x0200
f10: db 0xF0, 0x00, 0xD8                 ; LOCK ADD AL, BL (register form)
    CASE_END 10
    CASE_BEGIN 11, 6, 0x3F, 0x0100, 0x0200
f11: db 0xF0, 0x66, 0x9C                 ; LOCK PUSHFD (669C.MOO[30])
    CASE_END 11
    ; control: LOCK ADD [DI], AL is allowed (no fault; the byte at ES:0100 changes)
    CASE_BEGIN 12, 0, 0x3F, 0x0100, 0x0200
    mov byte [es:0x0100], 0x01
f12: db 0xF0, 0x00, 0x05                 ; LOCK ADD [DI], AL
    CASE_END 12

    ; (2) REP stopped by interrupt 13 after the iterations before the faulting one
    CASE_BEGIN 13, 13, 0x3E, 0x00010000, 0x0200
    mov edi, 0x0000FFFF
f13: db 0xF2, 0x67, 0xAA                 ; REPNE a32 STOSB (67AA.MOO[221])
    CASE_END 13
    CASE_BEGIN 14, 13, 0x3E, 0x00010000, 0x0200
    mov edi, 0x0000FFFF
f14: db 0xF3, 0x67, 0xAA                 ; REP a32 STOSB
    CASE_END 14
    CASE_BEGIN 15, 13, 0x3E, 0x00010000, 0x0200
    mov edi, 0x0000FFFE
f15: db 0xF3, 0x67, 0xAB                 ; REP a32 STOSW: the word at FFFE fits, 10000h faults
    CASE_END 15
    CASE_BEGIN 16, 13, 0x3E, 0x00000101, 0x00010000
    mov esi, 0x0000FFFF
f16: db 0xF3, 0x67, 0xA4                 ; REP a32 MOVSB: the source at 10000h faults
    CASE_END 16
    CASE_BEGIN 17, 13, 0x3E, 0x00010000, 0x0200
    mov edi, 0x0000FFFF
f17: db 0xF2, 0x67, 0xAE                 ; REPNE a32 SCASB (67AE.MOO[253])
    CASE_END 17
    CASE_BEGIN 18, 13, 0x3E, 0x0100, 0x00010000
    mov esi, 0x0000FFFF
f18: db 0xF3, 0x67, 0xAC                 ; REP a32 LODSB
    CASE_END 18
    CASE_BEGIN 19, 13, 0x3D, 0x00010000, 0x0200
    mov edi, 0x0000FFFE
f19: db 0xF3, 0x67, 0xAA                 ; REP a32 STOSB from FFFEh: two bytes, then the fault
    CASE_END 19

    ; (3) interrupted part way (16-bit addresses, DS = CS for the counters)
    mov ax, cs
    mov ds, ax
    STRINTR 0x301, 0xF2, 0xAA, 0x40, 1  ; REPNE STOSB, 64 bytes
    STRINTR 0x302, 0xF2, 0xAB, 0x20, 2  ; REPNE STOSW, 32 words
    STRINTR 0x303, 0xF3, 0xAA, 0x40, 1  ; REP STOSB (the reference form)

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

; interrupts 6 / 13: record the vector and the pushed IP, resume after the case (CASE_END drops
; the frame); registers other than BP are kept for the report
int6:
    mov word [cs:vec], 6
    jmp short int_common
int13:
    mov word [cs:vec], 13
    jmp short int_common
; INTR (vector 20h), section (3): record the interrupted IP and CX
int20:
    push bp
    mov bp, sp
    push ax
    mov ax, [bp + 2]
    mov [cs:sw_iip], ax
    mov [cs:sw_icx], cx
    pop ax
    pop bp
    iret
int_common:
    push bp
    mov bp, sp
    mov bp, [bp + 2]
    mov [cs:fip], bp
    pop bp
    jmp near [cs:resume]

report:
    mov dx, DATA_PORT
    mov ax, [cno]
    out dx, ax
    mov ax, [vec]
    out dx, ax
    mov ax, [fip]
    cmp word [vec], 0
    jne .d
    xor ax, ax
    jmp short .dd
.d: sub ax, [insn_at]
.dd:
    mov [fdelta], ax
    out dx, ax
    mov ax, [r_cx]
    out dx, ax
    mov ax, [r_di]
    out dx, ax
    mov ax, [r_di + 2]
    out dx, ax
    mov ax, [r_si]
    out dx, ax
    mov ax, [r_si + 2]
    out dx, ax
    mov ax, [e_vec]
    out dx, ax
    xor ax, ax
    out dx, ax
    mov ax, [e_cx]
    out dx, ax
    mov ax, [e_di]
    out dx, ax
    mov ax, [e_di + 2]
    out dx, ax
    mov ax, [e_si]
    out dx, ax
    mov ax, [e_si + 2]
    out dx, ax
    mov ax, [vec]
    cmp ax, [e_vec]
    jne .bad
    cmp word [fdelta], 0
    jne .bad
    mov ax, [r_cx]
    cmp ax, [e_cx]
    jne .bad
    mov eax, [r_di]
    cmp eax, [e_di]
    jne .bad
    mov eax, [r_si]
    cmp eax, [e_si]
    jne .bad
    ret
.bad:
    inc word [errs]
    ret

align 4
r_di:   dd 0
r_si:   dd 0
e_di:   dd 0
e_si:   dd 0
r_cx:   dw 0
errs:   dw 0
cno:    dw 0
vec:    dw 0
fip:    dw 0
fdelta: dw 0
resume: dw 0
insn_at: dw 0
sw_runs: dw 0
sw_mid:  dw 0
sw_bad:  dw 0
sw_d:    dw 0
sw_icx:  dw 0
sw_iip:  dw 0
e_vec:  dw 0
e_cx:   dw 0
