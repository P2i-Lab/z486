; p2i_pushf_rm.asm - P2i Lab: PUSHF / PUSHFD in real mode (lot r1, change "pushf")
;
; The real-mode and V86 routine of PUSHF / PUSHFD goes from six microcode words to four (7F9
; writes eSP and jumps to the store, its delay slot 7FA forms the EFLAGS image). This program
; runs the instruction in every real-mode form and sends what it sees to port E4, so that the
; base core and the changed core can be compared word for word; the cases whose result is
; architecturally fixed are also judged here (a mismatch sends EEEEh and the address after the
; failing check, and the status is FFh at the end).
;   01xx  one instruction after POPFD: PUSHF, PUSHFD, prefixed forms (F3, 26, 67, 66 67, 2E 66),
;         SP wrap (SP = 0, 2, 4, FFFEh), odd SP, ESP with a non-zero upper half (unchanged).
;         Sent: ESP after (2 words), the word at SS:SP, the word above, the word below (A5A5h).
;   02xx  sequences: PUSHF behind a PUSH, a POP right behind a PUSHF, PUSHF behind MOV SP /
;         ADD SP / SUB ESP / XCHG SP, PUSHF / POPF / PUSHF, a CALL into a PUSHF, mixed sizes.
;         Sent: ESP, EAX, ECX, the word at SS:SP and the four words below 8000h.
;   03xx  a flag-writing instruction (ALU, shifts, flag operations, SAHF, multiplies, bit tests,
;         CMPXCHG, XADD, loads and read-modify-writes with flags, DAA, CLI, STI) with PUSHF or
;         PUSHFD right behind it, then the same with three NOPs between: both images must be
;         equal (EFLAGS is read in the second word of the routine: the predecessor's flags
;         must be there). Sent: both images and ESP.
;   04xx  POPF / POPFD / IRET / IRETD right before PUSHF / PUSHFD; PUSHF / PUSHFD with TF set
;         (the trap after it: count, IP = the next instruction, SP, the image with TF).
;   05xx  PUSHFD at SP = 2 (the double word would cross offset FFFFh): reported, not judged
;         (vector seen, IP and SP at the fault, ESP after, the words at FFFEh and 0).
;   06xx  INTR from the bench a few cycles into a chain of 300 PUSHF or PUSHFD (IF = 1): the
;         interrupt must come at an instruction boundary of the chain with the matching SP,
;         and every image must be intact. Where it lands depends on the core's speed; what is
;         sent does not.
;   07xx  timing: 512 PUSHF and 512 PUSHFD back to back; the cycle counts go to port 80h (not
;         compared: the base core takes 6 cycles each, the changed core 4).
; Status port E0: 01 when every judged check passed, FFh otherwise.

BITS 16
org 0

STATUS_PORT    equ 0xE0
DATA_PORT      equ 0xE4
SIGNAL_PORT    equ 0xE8
SIG_CYC_PORT   equ 0xEC
SIG_INSTR_PORT equ 0xF0
SIG_VEC_PORT   equ 0xF4
CYCLE_PORT     equ 0xFC
TIME_PORT      equ 0x80
INTR_VEC       equ 0x20

STK_SEG  equ 0x2000                 ; SS and ES (linear 20000h)
CASE_SP  equ 0x8000                 ; the cases' stack
SCR_SP   equ 0x9000                 ; scratch stack for the POPF / POPFD that set the flags
SAFE_SP  equ 0xA000                 ; the reporting code's stack
MEMOP    equ 0xB000                 ; memory operand of the flag writers
CHAIN_N  equ 300

%macro PUTW 1
    mov ax, %1
    call put_ax
%endmacro

%macro CHK 2                        ; judged: %1 must equal %2
    cmp %1, %2
    je %%ok
    call bad
%%ok:
%endmacro

; FORM tag, ESP, EFLAGS (loaded by POPFD), {instruction}, operand size (2 / 4)
; Expected: SP - size, the upper half of ESP unchanged; the image (EFLAGS | 2) AND 7FD7h
; (PUSHF) or 00047FD7h (PUSHFD) at SS:SP; the word below it untouched.
%macro FORM 5
    PUTW %1
    mov bx, (%2) & 0xFFFF
    sub bx, 2
    mov word [es:bx], 0xA5A5
    sub bx, 2
    mov word [es:bx], 0xA5A5
    sub bx, 2
    mov word [es:bx], 0xA5A5
    mov esp, SCR_SP
    push dword %3
    popfd
    mov esp, %2
    %4
    mov [res_esp], esp
    mov bx, sp
    mov ax, [es:bx]
    mov [res_lo], ax
    add bx, 2
    mov ax, [es:bx]
    mov [res_hi], ax
    sub bx, 4
    mov ax, [es:bx]
    mov [res_below], ax
    mov esp, SAFE_SP
    push dword 0x00000002           ; (POPFD: AC, which POPF keeps, cleared too)
    popfd
    mov eax, [res_esp]
    call put_eax
    CHK eax, ((%2) & 0xFFFF0000) | (((%2) - (%5)) & 0xFFFF)
    mov ax, [res_lo]
    call put_ax
    mov ax, [res_hi]
    call put_ax
    mov ax, [res_below]
    call put_ax
    CHK word [res_lo], ((%3) | 2) & 0x7FD7
  %if %5 == 4
    CHK word [res_hi], ((((%3) | 2) & 0x47FD7) >> 16)
  %endif
    CHK word [res_below], 0xA5A5
%endmacro

; SEQ tag, FLAGS (POPF), {i1}, {i2}, {i3}: SP = 8000h with A5A5h in the four words below it,
; EAX = 11112222h, EBX = 33334444h, ECX = 55556666h; records ESP, EAX, ECX, [SS:SP] and the
; words at 7FFEh, 7FFCh, 7FFAh, 7FF8h (res_w); the caller judges them.
%macro SEQ 5
    PUTW %1
    mov word [es:CASE_SP-2], 0xA5A5
    mov word [es:CASE_SP-4], 0xA5A5
    mov word [es:CASE_SP-6], 0xA5A5
    mov word [es:CASE_SP-8], 0xA5A5
    mov esp, SCR_SP
    push word %2
    popf
    mov esp, CASE_SP
    mov eax, 0x11112222
    mov ebx, 0x33334444
    mov ecx, 0x55556666
    %3
    %4
    %5
    mov [res_esp], esp
    mov [res_eax], eax
    mov [res_ecx], ecx
    mov bx, sp
    mov ax, [es:bx]
    mov [res_lo], ax
    mov ax, [es:CASE_SP-2]
    mov [res_w], ax
    mov ax, [es:CASE_SP-4]
    mov [res_w+2], ax
    mov ax, [es:CASE_SP-6]
    mov [res_w+4], ax
    mov ax, [es:CASE_SP-8]
    mov [res_w+6], ax
    mov esp, SAFE_SP
    push dword 0x00000002           ; (POPFD: AC, which POPF keeps, cleared too)
    popfd
    mov eax, [res_esp]
    call put_eax
    mov eax, [res_eax]
    call put_eax
    mov eax, [res_ecx]
    call put_eax
    mov ax, [res_lo]
    call put_ax
    mov ax, [res_w]
    call put_ax
    mov ax, [res_w+2]
    call put_ax
    mov ax, [res_w+4]
    call put_ax
    mov ax, [res_w+6]
    call put_ax
%endmacro

; PAIR tag, FLAGS (POPF), EAX, EBX, ECX, EDX (also the double word at MEMOP), {writer}, size:
; writer + PUSHF (or PUSHFD) back to back, then writer + 3 NOPs + the same push.
%macro PAIR 8
    PUTW %1
    mov esp, CASE_SP
    push word %2
    popf
    mov edx, %6
    mov [es:MEMOP], edx
    mov eax, %3
    mov ebx, %4
    mov ecx, %5
    %7
  %if %8 == 2
    pushf
  %else
    pushfd
  %endif
    push word %2
    popf
    mov edx, %6
    mov [es:MEMOP], edx
    mov eax, %3
    mov ebx, %4
    mov ecx, %5
    %7
    nop
    nop
    nop
  %if %8 == 2
    pushf
  %else
    pushfd
  %endif
    mov [res_esp], esp
    mov eax, [es:CASE_SP-4]
    mov [res_eax], eax
    mov eax, [es:CASE_SP-8]
    mov [res_ecx], eax
    mov esp, SAFE_SP
    push dword 0x00000002           ; (POPFD: AC, which POPF keeps, cleared too)
    popfd
  %if %8 == 2
    mov ax, [res_eax+2]             ; behind the writer (7FFEh)
    call put_ax
    mov bx, ax
    mov ax, [res_eax]               ; after the NOPs (7FFCh)
    call put_ax
    CHK bx, ax
  %else
    mov eax, [res_eax]              ; behind the writer (7FFCh)
    call put_eax
    mov ebx, eax
    mov eax, [res_ecx]              ; after the NOPs (7FF8h)
    call put_eax
    CHK ebx, eax
  %endif
    mov eax, [res_esp]
    CHK eax, CASE_SP - 2 * %8
%endmacro

; SAMPLE tag, cycle delay, size: INTR from the bench during a chain of CHAIN_N pushes.
%macro SAMPLE 3
    PUTW %1
    mov word [int_count], 0
    mov esp, CASE_SP
    mov ax, %2
    out SIG_CYC_PORT, ax
    xor ax, ax
    out SIG_INSTR_PORT, ax
    mov ax, INTR_VEC
    out SIG_VEC_PORT, ax
    push dword 0x00000002           ; FLAGS 0202h in the chain (the XOR above set ZF / PF)
    popfd
    sti
    mov al, 1
    out SIGNAL_PORT, al
%%c:
  %if %3 == 2
    times CHAIN_N pushf
  %else
    times CHAIN_N db 0x66, 0x9C
  %endif
%%e:
    cli
    mov [res_esp], esp
    mov esp, SAFE_SP
    mov ax, [int_count]
    call put_ax
    CHK ax, 1
    mov ax, [int_flags]
    call put_ax
    CHK ax, 0x0202
    mov ax, [int_ip]
    sub ax, %%c
    cmp ax, %%e - %%c
    ja %%out
  %if %3 == 4
    test al, 1
    jnz %%out
  %endif
    shl ax, 1                       ; bytes pushed before the interrupt
    mov bx, CASE_SP
    sub bx, ax
    cmp bx, [int_sp]
    jne %%out
    mov ax, 1
    jmp %%rep
%%out:
    xor ax, ax
%%rep:
    call put_ax
    CHK ax, 1
    xor cx, cx
    mov bx, CASE_SP - CHAIN_N * %3
%%img:
    cmp word [es:bx], 0x0202
    je %%i1
    inc cx
%%i1:
  %if %3 == 4
    cmp word [es:bx+2], 0
    je %%i2
    inc cx
%%i2:
  %endif
    add bx, %3
    cmp bx, CASE_SP
    jb %%img
    mov ax, cx
    call put_ax
    CHK ax, 0
    mov eax, [res_esp]
    call put_eax
    CHK eax, CASE_SP - CHAIN_N * %3
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    xor ax, ax
    mov es, ax
    mov word [es:1*4], isr_db
    mov [es:1*4+2], cs
    mov word [es:8*4], isr_f8
    mov [es:8*4+2], cs
    mov word [es:12*4], isr_f12
    mov [es:12*4+2], cs
    mov word [es:13*4], isr_f13
    mov [es:13*4+2], cs
    mov word [es:INTR_VEC*4], isr_intr
    mov [es:INTR_VEC*4+2], cs
    mov ax, STK_SEG
    mov ss, ax
    mov esp, SAFE_SP
    mov es, ax
    mov word [mismatch], 0
    PUTW 0x5250

    ; ---- 01xx: the forms ----
    FORM 0x0101, 0x00008000, 0x00000002, {pushf}, 2
    FORM 0x0102, 0x00008000, 0xFFFFFEFF, {pushf}, 2
    FORM 0x0103, 0x00008000, 0xFFFFFEFF, {pushfd}, 4
    FORM 0x0104, 0x00008000, 0x00040002, {pushfd}, 4
    FORM 0x0105, 0x00008000, 0x00040CD5, {pushfd}, 4
    FORM 0x0106, 0x00008000, 0x00043000, {pushf}, 2
    FORM 0x0107, 0x00008000, 0x00000CD7, {db 0xF3, 0x9C}, 2
    FORM 0x0108, 0x00008000, 0x00000CD7, {db 0x26, 0x9C}, 2
    FORM 0x0109, 0x00008000, 0x00000CD7, {db 0x67, 0x9C}, 2
    FORM 0x010A, 0x00008000, 0x00040CD7, {db 0x66, 0x67, 0x9C}, 4
    FORM 0x010B, 0x00008000, 0x00040CD7, {db 0x2E, 0x66, 0x9C}, 4
    FORM 0x010C, 0x00008000, 0x00040CD7, {db 0xF3, 0x66, 0x9C}, 4
    FORM 0x0111, 0x00000000, 0x00000CD7, {pushf}, 2
    FORM 0x0112, 0x00000000, 0x00040CD7, {pushfd}, 4
    FORM 0x0113, 0x00000002, 0x00000CD7, {pushf}, 2
    FORM 0x0114, 0x00000004, 0x00040CD7, {pushfd}, 4
    FORM 0x0115, 0x0000FFFE, 0x00040CD7, {pushfd}, 4
    FORM 0x0116, 0x00007FFF, 0x00000CD7, {pushf}, 2
    FORM 0x0117, 0x00007FFF, 0x00040CD7, {pushfd}, 4
    FORM 0x0121, 0x12340010, 0x00000CD7, {pushf}, 2
    FORM 0x0122, 0xFFFF0000, 0x00040CD7, {pushfd}, 4
    FORM 0x0123, 0x80007FFE, 0x00043CD7, {pushf}, 2

    ; ---- 02xx: sequences ----
    SEQ 0x0201, 0x0CD7, {pushf}, {pushf}, {}
    CHK dword [res_esp], 0x00007FFC
    CHK word [res_w], 0x0CD7
    CHK word [res_w+2], 0x0CD7
    SEQ 0x0202, 0x0CD7, {push ax}, {pushf}, {}
    CHK dword [res_esp], 0x00007FFC
    CHK word [res_w], 0x2222
    CHK word [res_w+2], 0x0CD7
    SEQ 0x0203, 0x0CD7, {pushf}, {pop cx}, {}
    CHK dword [res_esp], 0x00008000
    CHK dword [res_ecx], 0x55550CD7
    CHK word [res_w], 0x0CD7
    SEQ 0x0204, 0x0CD7, {pushfd}, {pop ecx}, {}
    CHK dword [res_esp], 0x00008000
    CHK dword [res_ecx], 0x00000CD7
    CHK word [res_w], 0x0000
    CHK word [res_w+2], 0x0CD7
    SEQ 0x0205, 0x0CD7, {pushf}, {popf}, {pushf}
    CHK dword [res_esp], 0x00007FFE
    CHK word [res_w], 0x0CD7
    CHK word [res_w+2], 0xA5A5
    SEQ 0x0206, 0x0CD7, {push word 0x1234}, {pushfd}, {push ax}
    CHK dword [res_esp], 0x00007FF8
    CHK word [res_w], 0x1234
    CHK word [res_w+2], 0x0000
    CHK word [res_w+4], 0x0CD7
    CHK word [res_w+6], 0x2222
    SEQ 0x0207, 0x0CD7, {mov sp, CASE_SP - 0x10}, {pushf}, {}
    CHK dword [res_esp], 0x00007FEE
    CHK word [res_lo], 0x0CD7
    SEQ 0x0208, 0x0CD7, {add sp, -8}, {pushf}, {}
    CHK dword [res_esp], 0x00007FF6
    CHK word [res_lo], 0x0C03
    SEQ 0x0209, 0x0CD7, {mov ax, CASE_SP - 0x20}, {mov sp, ax}, {pushfd}
    CHK dword [res_esp], 0x00007FDC
    CHK word [res_lo], 0x0CD7
    SEQ 0x020A, 0x0CD7, {xchg ax, sp}, {pushf}, {}
    CHK dword [res_esp], 0x00002220
    CHK dword [res_eax], 0x11118000
    CHK word [res_lo], 0x0CD7
    SEQ 0x020B, 0x0CD7, {call sub_pf}, {sub_ret:}, {}
    CHK dword [res_esp], 0x00008000
    CHK dword [res_ecx], 0x55550CD7
    CHK word [res_w], sub_ret
    CHK word [res_w+2], 0x0CD7
    SEQ 0x020C, 0x0CD7, {pushf}, {push word 0x5678}, {pushfd}
    CHK dword [res_esp], 0x00007FF8
    CHK word [res_w], 0x0CD7
    CHK word [res_w+2], 0x5678
    CHK word [res_w+4], 0x0000
    CHK word [res_w+6], 0x0CD7
    SEQ 0x020D, 0x0CD7, {sub esp, 6}, {pushfd}, {}
    CHK dword [res_esp], 0x00007FF6
    CHK word [res_lo], 0x0416
    SEQ 0x020E, 0x0CD7, {pushfd}, {pushf}, {pushfd}
    CHK dword [res_esp], 0x00007FF6
    CHK word [res_w], 0x0000
    CHK word [res_w+2], 0x0CD7
    CHK word [res_w+4], 0x0CD7
    CHK word [res_w+6], 0x0000
    CHK word [res_lo], 0x0CD7

    ; ---- 03xx: flag writers right before the push ----
    PAIR 0x0301, 0x0002, 0x0000007F, 0x00000001, 0, 0, {add al, bl}, 2
    PAIR 0x0302, 0x0002, 0x0000FFFF, 0x00000001, 0, 0, {add ax, bx}, 2
    PAIR 0x0303, 0x0002, 0x80000000, 0x00000001, 0, 0, {sub eax, ebx}, 2
    PAIR 0x0304, 0x0002, 0, 0, 0x1234, 0x1234, {cmp cx, dx}, 2
    PAIR 0x0305, 0x0002, 0x0000007F, 0, 0, 0, {cmp al, 0x80}, 2
    PAIR 0x0306, 0x0002, 0x00008000, 0, 0, 0, {test ax, 0x8000}, 2
    PAIR 0x0307, 0x0003, 0x00007FFF, 0, 0, 0, {inc ax}, 2
    PAIR 0x0308, 0x0002, 0, 0x00008000, 0, 0, {dec bx}, 2
    PAIR 0x0309, 0x0002, 0, 0, 5, 0, {neg cx}, 2
    PAIR 0x030A, 0x0002, 0, 0, 0, 0, {neg cx}, 2
    PAIR 0x030B, 0x0002, 0x0000F0F0, 0x00000F0F, 0, 0, {and ax, bx}, 2
    PAIR 0x030C, 0x0002, 0x80000000, 0x00000001, 0, 0, {or eax, ebx}, 2
    PAIR 0x030D, 0x08D7, 0x00000055, 0, 0, 0, {xor al, al}, 2
    PAIR 0x030E, 0x0002, 0x0000C000, 0, 0, 0, {shl ax, 1}, 2
    PAIR 0x030F, 0x0002, 0, 3, 1, 0, {shr bx, cl}, 2
    PAIR 0x0310, 0x0002, 0, 0, 0, 0x00008001, {sar dx, 1}, 2
    PAIR 0x0311, 0x0002, 0x00008000, 0, 0, 0, {rol ax, 1}, 2
    PAIR 0x0312, 0x0003, 0, 2, 0, 0, {rcr bx, 1}, 2
    PAIR 0x0313, 0x0003, 0x0000FFFF, 0, 0, 0, {adc ax, bx}, 2
    PAIR 0x0314, 0x0003, 0, 0, 0, 0, {sbb cx, dx}, 2
    PAIR 0x0315, 0x0002, 0, 0, 0, 0, {stc}, 2
    PAIR 0x0316, 0x0003, 0, 0, 0, 0, {clc}, 2
    PAIR 0x0317, 0x0002, 0, 0, 0, 0, {cmc}, 2
    PAIR 0x0318, 0x0002, 0, 0, 0, 0, {std}, 2
    PAIR 0x0319, 0x0402, 0, 0, 0, 0, {cld}, 2
    PAIR 0x031A, 0x0002, 0x0000D500, 0, 0, 0, {sahf}, 2
    PAIR 0x031B, 0x0002, 0x00004000, 4, 0, 0, {imul bx}, 2
    PAIR 0x031C, 0x0002, 0x00000010, 0x10, 0, 0, {mul bl}, 2
    PAIR 0x031D, 0x0002, 0x00000008, 0, 0, 0, {bt ax, 3}, 2
    PAIR 0x031E, 0x0002, 0, 0, 5, 0, {bts bx, cx}, 2
    PAIR 0x031F, 0x0002, 0x00001234, 0, 0x1234, 0x5678, {cmpxchg cx, dx}, 2
    PAIR 0x0320, 0x0002, 0x00007FFF, 1, 0, 0, {xadd ax, bx}, 2
    PAIR 0x0321, 0x0002, 0x00007FFF, 0, 0, 1, {add ax, [es:MEMOP]}, 2
    PAIR 0x0322, 0x0002, 0x00001234, 0, 0, 0x1234, {cmp [es:MEMOP], ax}, 2
    PAIR 0x0323, 0x0002, 0, 0, 0, 0x80, {test byte [es:MEMOP], 0x80}, 2
    PAIR 0x0324, 0x0002, 0, 1, 0, 0xFFFF, {add [es:MEMOP], bx}, 2
    PAIR 0x0325, 0x0002, 0, 0, 0, 0x7FFF, {inc word [es:MEMOP]}, 2
    PAIR 0x0326, 0x0002, 0x0000009A, 0, 0, 0, {daa}, 2
    PAIR 0x0327, 0x0202, 0, 0, 0, 0, {cli}, 2
    PAIR 0x0328, 0x0002, 0, 0, 0, 0, {sti}, 2
    PAIR 0x0329, 0x0002, 0x7FFFFFFF, 1, 0, 0, {add eax, ebx}, 4
    PAIR 0x032A, 0x0002, 0, 0, 0, 1, {sub ecx, edx}, 4
    PAIR 0x032B, 0x0002, 0x0000D500, 0, 0, 0, {sahf}, 4
    PAIR 0x032C, 0x0002, 0, 0, 0, 0, {stc}, 4
    PAIR 0x032D, 0x0002, 0, 0, 0, 0x12345678, {cmp edx, [es:MEMOP]}, 4
    PAIR 0x032E, 0x0002, 0, 0, 0x80000000, 0, {neg ecx}, 4
    PAIR 0x032F, 0x0002, 0x00008000, 0, 0, 0, {test ax, 0x8000}, 4

    ; ---- 04xx: POPF / IRET before the push, TF ----
    PUTW 0x0401
    mov esp, CASE_SP
    push word 0x0CD7
    popf
    pushf
    mov [res_esp], esp
    mov ax, [es:CASE_SP-2]
    mov [res_lo], ax
    mov esp, SAFE_SP
    push dword 0x00000002           ; (POPFD: AC, which POPF keeps, cleared too)
    popfd
    mov eax, [res_esp]
    call put_eax
    CHK eax, 0x00007FFE
    mov ax, [res_lo]
    call put_ax
    CHK ax, 0x0CD7

    PUTW 0x0402
    mov esp, CASE_SP
    push dword 0x00040CD7
    popfd
    pushfd
    mov [res_esp], esp
    mov eax, [es:CASE_SP-4]
    mov [res_eax], eax
    mov esp, SAFE_SP
    push dword 0x00000002
    popfd
    mov eax, [res_esp]
    call put_eax
    CHK eax, 0x00007FFC
    mov eax, [res_eax]
    call put_eax
    CHK eax, 0x00040CD7

    PUTW 0x0403
    mov esp, CASE_SP
    push word 0x0CD7
    push cs
    push word m3_after
    iret
m3_after:
    pushf
    mov [res_esp], esp
    mov ax, [es:CASE_SP-2]
    mov [res_lo], ax
    mov esp, SAFE_SP
    push dword 0x00000002           ; (POPFD: AC, which POPF keeps, cleared too)
    popfd
    mov eax, [res_esp]
    call put_eax
    CHK eax, 0x00007FFE
    mov ax, [res_lo]
    call put_ax
    CHK ax, 0x0CD7

    PUTW 0x0404
    mov esp, CASE_SP
    ; P2i Lab: AC (bit 18) left clear here: z486's real-mode IRETD masks EFLAGS with 1FFFFh (the
    ; 386 microcode) and drops AC, where a 486 loads it; that is a separate defect, not this test's
    push dword 0x00000CD7
    mov ax, cs
    movzx eax, ax
    push eax
    push dword m4_after
    iretd
m4_after:
    pushfd
    mov [res_esp], esp
    mov eax, [es:CASE_SP-4]
    mov [res_eax], eax
    mov esp, SAFE_SP
    push dword 0x00000002
    popfd
    mov eax, [res_esp]
    call put_eax
    CHK eax, 0x00007FFC
    mov eax, [res_eax]
    call put_eax
    CHK eax, 0x00000CD7

    PUTW 0x0405                     ; PUSHF with TF: the trap comes after it
    mov word [db_count], 0
    mov esp, CASE_SP
    push word 0x0102
    popf
    pushf
m5_after:
    mov [res_esp], esp
    mov ax, [es:CASE_SP-2]
    mov [res_lo], ax
    mov esp, SAFE_SP
    mov ax, [db_count]
    call put_ax
    CHK ax, 1
    mov ax, [db_ip]
    call put_ax
    CHK ax, m5_after
    mov ax, [db_sp]
    call put_ax
    CHK ax, CASE_SP - 2
    mov ax, [res_lo]
    call put_ax
    CHK ax, 0x0102
    mov eax, [res_esp]
    call put_eax
    CHK eax, 0x00007FFE

    PUTW 0x0406                     ; PUSHFD with TF
    mov word [db_count], 0
    mov esp, CASE_SP
    push dword 0x00040102
    popfd
    pushfd
m6_after:
    mov [res_esp], esp
    mov eax, [es:CASE_SP-4]
    mov [res_eax], eax
    mov esp, SAFE_SP
    push dword 0x00000002
    popfd
    mov ax, [db_count]
    call put_ax
    CHK ax, 1
    mov ax, [db_ip]
    call put_ax
    CHK ax, m6_after
    mov ax, [db_sp]
    call put_ax
    CHK ax, CASE_SP - 4
    mov eax, [res_eax]
    call put_eax
    CHK eax, 0x00040102
    mov eax, [res_esp]
    call put_eax
    CHK eax, 0x00007FFC

    ; ---- 05xx: PUSHFD at SP = 2 (reported) ----
    PUTW 0x0501
    mov word [flt_vec], 0
    mov word [flt_ip], 0
    mov word [flt_sp], 0
    mov word [flt_skip], 2
    mov word [flt_exp], f1_site
    mov word [es:0xFFFE], 0xA5A5
    mov word [es:0x0000], 0xA5A5
    mov esp, SCR_SP
    push word 0x0CD7
    popf
    mov esp, 0x00000002
f1_site:
    db 0x66, 0x9C
    mov [res_esp], esp
    mov esp, SAFE_SP
    push dword 0x00000002           ; (POPFD: AC, which POPF keeps, cleared too)
    popfd
    mov word [flt_exp], 0xFFFF
    mov ax, [flt_vec]
    call put_ax
    mov ax, [flt_ip]
    sub ax, f1_site
    call put_ax
    mov ax, [flt_sp]
    call put_ax
    mov eax, [res_esp]
    call put_eax
    mov ax, [es:0xFFFE]
    call put_ax
    mov ax, [es:0x0000]
    call put_ax
    cmp word [flt_vec], 0
    je .f1_none
    CHK word [flt_ip], f1_site      ; a fault names the PUSHFD, with the SP it started with
    CHK word [flt_sp], 0x0002
    CHK dword [res_esp], 0x00000002
.f1_none:

    ; ---- 06xx: INTR during a chain ----
    SAMPLE 0x0601, 60, 2
    SAMPLE 0x0602, 149, 2
    SAMPLE 0x0603, 263, 2
    SAMPLE 0x0604, 97, 4
    SAMPLE 0x0605, 211, 4

    ; ---- 07xx: timing (cycle counts to port 80h only) ----
    PUTW 0x0701
    mov esp, CASE_SP
    in eax, CYCLE_PORT
    mov [t0], eax
    times 512 pushf
    in eax, CYCLE_PORT
    mov [t1], eax
    mov esp, CASE_SP
    times 512 db 0x66, 0x9C
    in eax, CYCLE_PORT
    mov [t2], eax
    mov esp, SAFE_SP
    mov eax, [t1]
    sub eax, [t0]
    out TIME_PORT, eax
    mov eax, [t2]
    sub eax, [t1]
    out TIME_PORT, eax

    ; ---- the end ----
    PUTW 0x0FFF
    mov ax, [mismatch]
    call put_ax
    cmp word [mismatch], 0
    jne .fail
    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $
.fail:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

sub_pf:                             ; SEQ 020Bh: a near CALL straight into a PUSHF
    pushf
    pop cx
    ret

put_ax:
    out DATA_PORT, ax
    ret
put_eax:
    out DATA_PORT, ax
    ror eax, 16
    out DATA_PORT, ax
    ror eax, 16
    ret
bad:                                ; a judged check failed: EEEEh and the address after the call
    inc word [mismatch]
    push ax
    push bp
    mov bp, sp
    mov ax, 0xEEEE
    out DATA_PORT, ax
    mov ax, [bp+4]
    out DATA_PORT, ax
    pop bp
    pop ax
    ret

isr_db:                             ; TF trap: count, IP, SP at the boundary; clear TF
    push bp
    mov bp, sp
    push ax
    inc word [db_count]
    mov ax, [bp+2]
    mov [db_ip], ax
    lea ax, [bp+8]
    mov [db_sp], ax
    and word [bp+6], 0xFEFF
    pop ax
    pop bp
    iret

isr_f8:
    mov word [flt_vec], 8
    jmp isr_flt
isr_f12:
    mov word [flt_vec], 12
    jmp isr_flt
isr_f13:
    mov word [flt_vec], 13
isr_flt:                            ; record IP and SP at the fault, skip the instruction
    push bp
    mov bp, sp
    push ax
    mov ax, [bp+2]
    mov [flt_ip], ax
    cmp ax, [flt_exp]
    jne flt_stop
    lea ax, [bp+8]
    mov [flt_sp], ax
    mov ax, [flt_skip]
    add [bp+2], ax
    pop ax
    pop bp
    iret
flt_stop:                           ; a fault anywhere else: DEADh, vector, IP; status FFh
    mov ax, 0xDEAD
    out DATA_PORT, ax
    mov ax, [flt_vec]
    out DATA_PORT, ax
    mov ax, [flt_ip]
    out DATA_PORT, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

isr_intr:                           ; INTR: count, IP, FLAGS and SP at the boundary
    push bp
    mov bp, sp
    push ax
    inc word [int_count]
    mov ax, [bp+2]
    mov [int_ip], ax
    mov ax, [bp+6]
    mov [int_flags], ax
    lea ax, [bp+8]
    mov [int_sp], ax
    pop ax
    pop bp
    iret

align 4
res_esp:   dd 0
res_eax:   dd 0
res_ecx:   dd 0
t0:        dd 0
t1:        dd 0
t2:        dd 0
res_lo:    dw 0
res_hi:    dw 0
res_below: dw 0
res_w:     times 4 dw 0
mismatch:  dw 0
db_count:  dw 0
db_ip:     dw 0
db_sp:     dw 0
flt_vec:   dw 0
flt_ip:    dw 0
flt_sp:    dw 0
flt_skip:  dw 0
flt_exp:   dw 0xFFFF                ; IP of the one instruction allowed to fault
int_count: dw 0
int_ip:    dw 0
int_sp:    dw 0
int_flags: dw 0
