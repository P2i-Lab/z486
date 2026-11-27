; p2i_nopf_bench.asm - P2i Lab: cycle bench of CALL / JMP r/m (FF /2, /3, /4, /5) in real mode
; (lot r1, change "nopf", edit_r1_nopf.py, timing study 6 cj-6). Two configurations run this same
; program: p2i_nopf_bench (the bench's default memory) and p2i_nopf_bench_sdram
; (mem_latency 7, +mem_beat_gap=1: a line fill of about 13 cycles, as the MiSTer SDRAM).
;
; The changed core stops the sequential prefetch from the issue of FF /2-/5 to its flush. A
; sequential request launched in that window and still in flight at the flush makes the target
; request wait (a queued redirect). The sections below create that window in every phase:
;   1x warm sweeps, WARM_N passes of a chain of 16 sites per form, the FF at landing offset k of
;      its 64-byte block (k = 0..15: 16 - k bytes of its line buffered after the jump that lands
;      there, so the FF's own pop leaves room for a request in the window for some k):
;      10 JMP [m]  11 CALL [m]  12 LODSW / JMP AX  13 LODSW / CALL AX  14 JMP FAR [m]
;      15 CALL FAR [m]  16 66 JMP [m32]  17 LODSD / 66 CALL EAX
;   2x one-shot cold chains, 64 never-touched 64-byte blocks each:
;      20 JMP [CS:BX+t] with its jump table right after it (the classic switch)
;      21 CALL [m] (pointer in the block's last line)  22 LODSW / JMP AX
;      23 CALL FAR [m]  24 JMP FAR [m]
;   3x the cases where the change can cost cycles (cold lines the blocked request would have
;      brought and that are needed at once; reported, see edit_r1_nopf.py):
;      30 JMP [m] to the next line of its own block  31 JMP [m] two lines ahead
;      32 CALL [m] to a RET, the code after the return running 40 bytes on
; Port E4 (independent of timing; base7 and the changed core must send the same words): per
; section its number, the passes run, SI consumed (register forms) and SP after - before (0); at
; the end the error count and the first failing section. Port 80h: per section 8000h + number,
; then its cycles (the bench's counter, port FCh). A wrong landing executes an INT 3 filler byte:
; status FFh.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
TIME_PORT   equ 0x80
CYCLE_PORT  equ 0xFC
SP0         equ 0xF000
CS_VAL      equ 0x1000              ; the bench loads real-mode code at 10000h (CS 1000h)
WARM_N      equ 40

%macro EMIT 1
    push ax
    mov ax, %1
    call emit_ax
    pop ax
%endmacro

%macro TSTART 0
    push eax
    in eax, CYCLE_PORT
    mov [t0], eax
    pop eax
%endmacro

%macro TSTOP 1
    push eax
    in eax, CYCLE_PORT
    sub eax, [t0]
    push eax
    mov eax, 0x8000 + %1
    out TIME_PORT, eax
    pop eax
    out TIME_PORT, eax
    pop eax
%endmacro

; ---------------------------------------------------------------- warm sites
; form, area offset: 16 sites, site k's FF at offset k of a 64-byte block
%macro WSITES 2
%assign k 0
%rep 16
%assign n k + 1
    times (%2) + 64*k + k - ($ - $$) db 0xCC
ws%1_%+k:
  %if %1 == 0
    jmp [wp0 + 2*k]
  %elif %1 == 1
    call [wp1 + 2*k]
  %elif %1 == 2
    lodsw
    jmp ax
  %elif %1 == 3
    lodsw
    call ax
  %elif %1 == 4
    jmp far [wfp4 + 4*k]
  %elif %1 == 5
    call far [wfp5 + 4*k]
  %elif %1 == 6
    jmp dword [wp6 + 4*k]
  %else
    lodsd
    call eax
  %endif
%assign k k + 1
%endrep
    times (%2) + 64*16 - ($ - $$) db 0xCC
%endmacro

; the 16 targets of form %1: sites 1..15, then its tail (word, far or dword entries)
%macro WTAB 2
%assign k 1
%rep 15
  %if %2 == 2
    dw ws%1_%+k
  %elif %2 == 4
    dw ws%1_%+k, CS_VAL
  %else
    dd ws%1_%+k
  %endif
%assign k k + 1
%endrep
  %if %2 == 2
    dw tw%1
  %elif %2 == 4
    dw tw%1, CS_VAL
  %else
    dd tw%1
  %endif
%endmacro

; warm driver: form, register table (0: none), section number, bytes of SI per site (0: none)
%macro WARM 4
    mov word [pass], 0
    mov [save_sp], sp
    TSTART
%%loop:
%if %4 != 0
    mov si, %2
%endif
    jmp ws%1_0
tw%1:
    mov sp, [save_sp]
    inc word [pass]
    cmp word [pass], WARM_N
    jb %%loop
    TSTOP %3
    mov [sp_after], sp
    mov word [sect], %3
    mov ax, 0
%if %4 != 0
    mov ax, si
    sub ax, %2
%endif
    mov dx, 16 * %4
    call report
%endmacro

; ---------------------------------------------------------------- cold chains
%macro CLAND 1                          ; landing offset of block %1: 0..11
%assign L ((%1) * 5) % 12
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, SP0
    xor ax, ax
    mov fs, ax
    mov word [fs:0x03*4], stray_int3
    mov [fs:0x03*4 + 2], cs
    mov word [errors], 0
    mov word [first_bad], 0
    mov ax, cs
    cmp ax, CS_VAL
    je cs_ok
    mov word [sect], 0x01
    call note_bad
cs_ok:
    xor bx, bx

    ; ---------------------------------------------------------------- 2x cold chains (first)
    mov [save_sp], sp
    TSTART
    jmp c0b_0
c0_tail:
    TSTOP 0x20
    mov word [sect], 0x20
    mov word [pass], 1
    mov [sp_after], sp
    xor ax, ax
    xor dx, dx
    call report

    mov [save_sp], sp
    TSTART
    jmp c1b_0
c1_tail:
    mov sp, [save_sp]
    TSTOP 0x21
    mov word [sect], 0x21
    mov [sp_after], sp
    xor ax, ax
    xor dx, dx
    call report

    mov [save_sp], sp
    mov si, c2tab
    TSTART
    jmp c2b_0
c2_tail:
    TSTOP 0x22
    mov word [sect], 0x22
    mov [sp_after], sp
    mov ax, si
    sub ax, c2tab
    mov dx, 2 * 64
    call report

    mov [save_sp], sp
    TSTART
    jmp c3b_0
c3_tail:
    mov sp, [save_sp]
    TSTOP 0x23
    mov word [sect], 0x23
    mov [sp_after], sp
    xor ax, ax
    xor dx, dx
    call report

    mov [save_sp], sp
    TSTART
    jmp c4b_0
c4_tail:
    TSTOP 0x24
    mov word [sect], 0x24
    mov [sp_after], sp
    xor ax, ax
    xor dx, dx
    call report

    ; ---------------------------------------------------------------- 3x the costly cases
    mov [save_sp], sp
    TSTART
    jmp x0b_0
x0_tail:
    TSTOP 0x30
    mov word [sect], 0x30
    mov [sp_after], sp
    xor ax, ax
    xor dx, dx
    call report

    mov [save_sp], sp
    TSTART
    jmp x1b_0
x1_tail:
    TSTOP 0x31
    mov word [sect], 0x31
    mov [sp_after], sp
    xor ax, ax
    xor dx, dx
    call report

    mov [save_sp], sp
    TSTART
    jmp x2b_0
x2_tail:
    TSTOP 0x32
    mov word [sect], 0x32
    mov [sp_after], sp
    xor ax, ax
    xor dx, dx
    call report

    ; ---------------------------------------------------------------- 1x warm sweeps
    WARM 0, 0, 0x10, 0
    WARM 1, 0, 0x11, 0
    WARM 2, wp2, 0x12, 2
    WARM 3, wp3, 0x13, 2
    WARM 4, 0, 0x14, 0
    WARM 5, 0, 0x15, 0
    WARM 6, 0, 0x16, 0
    WARM 7, wp7, 0x17, 4

    ; ---------------------------------------------------------------- end
    EMIT 0xFFF
    EMIT [errors]
    EMIT [first_bad]
    mov ax, [errors]
    neg ax
    sbb al, al
    or al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

stray_int3:                         ; an INT 3 filler byte was executed: a wrong landing
    EMIT 0xEEC
    push bp
    mov bp, sp
    EMIT [bp + 2]
    EMIT [sect]
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

emit_ax:
    push eax
    movzx eax, ax
    out DATA_PORT, eax
    pop eax
    ret

note_bad:
    inc word [errors]
    cmp word [first_bad], 0
    jne nb_r
    push ax
    mov ax, [sect]
    mov [first_bad], ax
    pop ax
nb_r:
    ret

report:                             ; section, passes, SI consumed (AX; expected DX), SP delta
    EMIT [sect]
    EMIT [pass]
    call emit_ax
    push ax
    mov ax, [sp_after]
    sub ax, [save_sp]
    call emit_ax
    cmp ax, 0
    pop ax
    jne rp_bad
    cmp ax, dx
    jne rp_bad
    cmp word [pass], 0
    jne rp_ok
rp_bad:
    call note_bad
rp_ok:
    mov word [pass], 1
    ret

retonly:
    ret

; ---------------------------------------------------------------- data (warm tables)
align 16
wp0:    WTAB 0, 2
wp1:    WTAB 1, 2
wp2:    WTAB 2, 2
wp3:    WTAB 3, 2
wfp4:   WTAB 4, 4
wfp5:   WTAB 5, 4
wp6:    WTAB 6, 8
wp7:    WTAB 7, 8
p_retonly: dw retonly

align 16
errors:     dw 0
first_bad:  dw 0
sect:       dw 0
pass:       dw 0
save_sp:    dw 0
sp_after:   dw 0
t0:         dd 0

; ---------------------------------------------------------------- warm sites, 1000h-2FFFh
times 0x1000 - ($ - $$) db 0xCC
    WSITES 0, 0x1000
    WSITES 1, 0x1400
    WSITES 2, 0x1800
    WSITES 3, 0x1C00
    WSITES 4, 0x2000
    WSITES 5, 0x2400
    WSITES 6, 0x2800
    WSITES 7, 0x2C00

; ---------------------------------------------------------------- cold chains, 4000h-AFFFh
; 20: JMP [CS:BX + t], t = the word right after the JMP (BX = 0)
times 0x4000 - ($ - $$) db 0xCC
%assign i 0
%rep 64
CLAND i
%assign n i + 1
    times 0x4000 + 64*i + L - ($ - $$) db 0xCC
c0b_%+i:
    jmp [cs:bx + c0t_%+i]
c0t_%+i:
  %if i < 63
    dw c0b_%+n
  %else
    dw c0_tail
  %endif
%assign i i + 1
%endrep
; 21: CALL [CS:p], p in the block's last line
times 0x5000 - ($ - $$) db 0xCC
%assign i 0
%rep 64
CLAND i
%assign n i + 1
    times 0x5000 + 64*i + L - ($ - $$) db 0xCC
c1b_%+i:
    call [cs:c1p_%+i]
    times 0x5000 + 64*i + 48 - ($ - $$) db 0xCC
c1p_%+i:
  %if i < 63
    dw c1b_%+n
  %else
    dw c1_tail
  %endif
%assign i i + 1
%endrep
; 22: LODSW / JMP AX (the table c2tab)
times 0x6000 - ($ - $$) db 0xCC
%assign i 0
%rep 64
CLAND i
    times 0x6000 + 64*i + L - ($ - $$) db 0xCC
c2b_%+i:
    lodsw
    jmp ax
%assign i i + 1
%endrep
; 23: CALL FAR [CS:p], p in the block's last line
times 0x7000 - ($ - $$) db 0xCC
%assign i 0
%rep 64
CLAND i
%assign n i + 1
    times 0x7000 + 64*i + L - ($ - $$) db 0xCC
c3b_%+i:
    call far [cs:c3p_%+i]
    times 0x7000 + 64*i + 48 - ($ - $$) db 0xCC
c3p_%+i:
  %if i < 63
    dw c3b_%+n, CS_VAL
  %else
    dw c3_tail, CS_VAL
  %endif
%assign i i + 1
%endrep
; 24: JMP FAR [CS:p], p in the block's last line
times 0x8000 - ($ - $$) db 0xCC
%assign i 0
%rep 64
CLAND i
%assign n i + 1
    times 0x8000 + 64*i + L - ($ - $$) db 0xCC
c4b_%+i:
    jmp far [cs:c4p_%+i]
    times 0x8000 + 64*i + 48 - ($ - $$) db 0xCC
c4p_%+i:
  %if i < 63
    dw c4b_%+n, CS_VAL
  %else
    dw c4_tail, CS_VAL
  %endif
%assign i i + 1
%endrep
; 30: JMP [CS:p] at offset 8 to offset 16 of its block (the next line), then on to the next block
times 0x9000 - ($ - $$) db 0xCC
%assign i 0
%rep 32
%assign n i + 1
    times 0x9000 + 64*i + 8 - ($ - $$) db 0xCC
x0b_%+i:
    jmp [cs:x0p_%+i]
    times 0x9000 + 64*i + 16 - ($ - $$) db 0xCC
x0t_%+i:
    jmp [cs:x0q_%+i]
%assign i i + 1
%endrep
; 31: the same, the target 32 bytes on (two lines ahead)
times 0x9800 - ($ - $$) db 0xCC
%assign i 0
%rep 32
%assign n i + 1
    times 0x9800 + 64*i + 8 - ($ - $$) db 0xCC
x1b_%+i:
    jmp [cs:x1p_%+i]
    times 0x9800 + 64*i + 32 - ($ - $$) db 0xCC
x1t_%+i:
    jmp [cs:x1q_%+i]
%assign i i + 1
%endrep
; 32: CALL [CS:p_retonly], then 39 NOPs and JMP [CS:p] to the next block
times 0xA000 - ($ - $$) db 0xCC
%assign i 0
%rep 32
    times 0xA000 + 64*i - ($ - $$) db 0xCC
x2b_%+i:
    call [cs:p_retonly]
    times 0xA000 + 64*i + 44 - ($ - $$) db 0x90
    jmp [cs:x2p_%+i]
%assign i i + 1
%endrep

; ---------------------------------------------------------------- cold tables, B000h
times 0xB000 - ($ - $$) db 0xCC
c2tab:
%assign i 1
%rep 63
    dw c2b_%+i
%assign i i + 1
%endrep
    dw c2_tail
align 16
%assign i 0
%rep 32
%assign n i + 1
x0p_%+i: dw x0t_%+i
  %if i < 31
x0q_%+i: dw x0b_%+n
x1p_%+i: dw x1t_%+i
x1q_%+i: dw x1b_%+n
x2p_%+i: dw x2b_%+n
  %else
x0q_%+i: dw x0_tail
x1p_%+i: dw x1t_%+i
x1q_%+i: dw x1_tail
x2p_%+i: dw x2_tail
  %endif
%assign i i + 1
%endrep
