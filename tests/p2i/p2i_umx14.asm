; p2i_umx14.asm (P2i Lab, 2026-12-14): x87 stores of ST(0) under 0x133A (WinPlay3's control word: IM and ZM
; unmasked, DM, OM, UM and PM masked), CR0.NE = 1 (#MF), most of them once the x87 is idle. On a 486 a store of
; an SNaN to m32 / m64 raises IE, unmasked here: it stores nothing and does not pop; IE and ES are set and #MF
; comes at the next waiting x87 instruction (the FWAIT; FNSTSW AX before it does not wait). A store of an empty
; ST(0) raises IE and SF the same way. The other stores store their result, OE and UE masked (FST raises no DE).
; FLD m80, FLD ST(i), FXCH, FST(P) ST(i) and FRSTOR move an SNaN without an exception.
; z486 (umx14, the Fast core): when the FPU is idle and ST(0) holds a plain number (a valid or zero tag, per
; register slot, from the last value written there), a store of ST(0) goes on at once, as under a masked control
; word; the SNaN cases below must not (+p2i_umx14_break: the slot's value is not looked at, the store goes on and
; then stops: UMX3-STCHECK, the CPU's store word waits for ever).
;   1-3  FST m32 of an SNaN (FLD m80) 0, 2 and 8 NOPs after FLDCW      4  FSTP m32 of it (no pop)
;   5    FST m64 of it                    6-7  the SNaN in ST(0) by FXCH, 0 and 8 NOPs before the store
;   8-9  by FLD ST(0), 0 and 8 NOPs       10   by FINCSTP          11   by FSTP ST(0) (the value above popped)
;   12   a plain slot overwritten by the SNaN (FSTP ST(1)), then ST(0)
;   13   an SNaN slot overwritten by 1.5 (FSTP ST(1)): 1.5 stored
;   14   the SNaN brought back by FRSTOR over a slot that held 1.5 (FNSAVE, FLD 1.5, FRSTOR)
;   15   FST m32 of an empty ST(0) (IE, SF)
;   16   1.5      17  1e300 (OE masked: +inf)     18  1e-40 (UE masked: the denormal)     19  +inf
;   20   a QNaN   21  an m80 denormal (UE masked: +0)
; Port E4, per case: C000h + case; the destination's five words (A5A5h: not written); the fault count after
; FNSTSW AX (low byte) and after FWAIT (high byte); the saved IP of the first fault (0: none); for a fault, the
; handler's FIP 15:0, FIP 19:16 << 12 | FOP, FDP 15:0; the status word's bits 7:0 but PE (the handler's image
; for a fault, else the status at the end); TOP at the end (bits 13:11). Then the error count. Status E0: 01
; when every word is the 486's, else FF.
BITS 16
org 0
STATUS_PORT equ 0xE0
OUT_PORT    equ 0xE4

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0xFFF0
    push es
    xor ax, ax
    mov es, ax
    mov word [es:16 * 4], fpu_fault
    mov ax, cs
    mov word [es:16 * 4 + 2], ax
    pop es
    mov eax, cr0
    or eax, 0x20                             ; NE: vector 16
    mov cr0, eax
    mov word [errs], 0
    xor eax, eax
    mov ax, cs
    shl eax, 4
    mov [base], eax                          ; the linear base of the code and the data
    jmp cases

; put_cmp: AX to port E4, one more error when AX differs from DX
put_cmp:
    out OUT_PORT, ax
    cmp ax, dx
    je .ok
    inc word [errs]
.ok:
    ret

%macro CASE 1
    mov ax, 0xC000 + %1
    out OUT_PORT, ax
%endmacro
%macro NOPS 1
%if %1
    times %1 nop
%endif
%endmacro
; PREP cw: FNINIT, that control word, the sentinel at dst, the fault record cleared
%macro PREP 1
    fninit
    fldcw word [%1]
    mov dword [dst], 0xA5A5A5A5
    mov dword [dst + 4], 0xA5A5A5A5
    mov word [dst + 8], 0xA5A5
    mov byte [fault_seen], 0
    mov word [fault_ip], 0
    mov di, env_buf
    xor ax, ax
    mov cx, 7
    rep stosw
%endmacro
; TO133A: the flags cleared, then 0x133A (after loads made under every exception masked)
%macro TO133A 0
    fnclex
    fldcw word [cw_133a]
%endmacro
; DONE label, FOP, fault (1 / 0), the five words of dst, status bits, TOP: after the store at label
%macro DONE 10
    fnstsw ax                               ; no wait: no fault here
    mov bl, [fault_seen]
%%fw:
    fwait                                   ; #MF here when the store stopped
    mov bh, [fault_seen]
    mov ax, [dst]
    mov dx, %4
    call put_cmp
    mov ax, [dst + 2]
    mov dx, %5
    call put_cmp
    mov ax, [dst + 4]
    mov dx, %6
    call put_cmp
    mov ax, [dst + 6]
    mov dx, %7
    call put_cmp
    mov ax, [dst + 8]
    mov dx, %8
    call put_cmp
    mov ax, bx
    mov dx, (%3) << 8
    call put_cmp
    mov ax, [fault_ip]
%if %3
    mov dx, %%fw
%else
    mov dx, 0
%endif
    call put_cmp
%if %3
    mov ecx, [base]
    add ecx, %1
    mov ax, [env_buf + 6]
    mov dx, cx
    call put_cmp                            ; FIP 15:0
    shr ecx, 4
    and cx, 0xF000
    or cx, %2
    mov ax, [env_buf + 8]
    mov dx, cx
    call put_cmp                            ; FIP 19:16 << 12 | FOP
    mov ecx, [base]
    add ecx, dst
    mov ax, [env_buf + 10]
    mov dx, cx
    call put_cmp                            ; FDP 15:0
    mov ax, [env_buf + 2]
%else
    fnstsw ax
%endif
    and ax, 0x00DF
    mov dx, %9
    call put_cmp
    fnstsw ax
    and ax, 0x3800
    mov dx, (%10) << 11
    call put_cmp
    fninit
%endmacro
%define NW 0xA5A5

cases:
    CASE 1
    PREP cw_all
    fld tword [snan80]                       ; (no exception for an m80 SNaN)
    TO133A
    NOPS 0
S01: fst dword [dst]                         ; D9 /2: FOP 116h
    DONE S01, 0x116, 1, NW, NW, NW, NW, NW, 0x81, 7
    CASE 2
    PREP cw_all
    fld tword [snan80]
    TO133A
    NOPS 2
S02: fst dword [dst]
    DONE S02, 0x116, 1, NW, NW, NW, NW, NW, 0x81, 7
    CASE 3
    PREP cw_all
    fld tword [snan80]
    TO133A
    NOPS 8
S03: fst dword [dst]
    DONE S03, 0x116, 1, NW, NW, NW, NW, NW, 0x81, 7
    CASE 4
    PREP cw_all
    fld tword [snan80]
    TO133A
    NOPS 8
S04: fstp dword [dst]                        ; D9 /3: 11Eh
    DONE S04, 0x11E, 1, NW, NW, NW, NW, NW, 0x81, 7
    CASE 5
    PREP cw_all
    fld tword [snan80]
    TO133A
    NOPS 8
S05: fst qword [dst]                         ; DD /2: 516h
    DONE S05, 0x516, 1, NW, NW, NW, NW, NW, 0x81, 7
    CASE 6
    PREP cw_all
    fld tword [snan80]
    fld1
    TO133A
    NOPS 8
    fxch
    NOPS 0
S06: fst dword [dst]
    DONE S06, 0x116, 1, NW, NW, NW, NW, NW, 0x81, 6
    CASE 7
    PREP cw_all
    fld tword [snan80]
    fld1
    TO133A
    NOPS 8
    fxch
    NOPS 8
S07: fst dword [dst]
    DONE S07, 0x116, 1, NW, NW, NW, NW, NW, 0x81, 6
    CASE 8
    PREP cw_all
    fld tword [snan80]
    TO133A
    NOPS 8
    fld st0                                  ; (no exception for FLD ST(i) of an SNaN)
    NOPS 0
S08: fst dword [dst]
    DONE S08, 0x116, 1, NW, NW, NW, NW, NW, 0x81, 6
    CASE 9
    PREP cw_all
    fld tword [snan80]
    TO133A
    NOPS 8
    fld st0
    NOPS 8
S09: fst dword [dst]
    DONE S09, 0x116, 1, NW, NW, NW, NW, NW, 0x81, 6
    CASE 10
    PREP cw_all
    fld tword [snan80]
    fld1
    TO133A
    NOPS 8
    fincstp                                  ; ST(0): the SNaN again, no write
    NOPS 8
S10: fst dword [dst]
    DONE S10, 0x116, 1, NW, NW, NW, NW, NW, 0x81, 7
    CASE 11
    PREP cw_all
    fld tword [snan80]
    fld1
    TO133A
    NOPS 8
    fstp st0                                 ; 1.0 popped: ST(0) the SNaN
    NOPS 0
S11: fst dword [dst]
    DONE S11, 0x116, 1, NW, NW, NW, NW, NW, 0x81, 7
    CASE 12
    PREP cw_all
    fld qword [r1_5]
    fld tword [snan80]
    fstp st1                                 ; the SNaN over 1.5's slot (no exception), popped
    TO133A
    NOPS 8
S12: fst dword [dst]
    DONE S12, 0x116, 1, NW, NW, NW, NW, NW, 0x81, 7
    CASE 13
    PREP cw_all
    fld tword [snan80]
    fld qword [r1_5]
    fstp st1                                 ; 1.5 over the SNaN's slot, popped
    TO133A
    NOPS 8
S13: fst dword [dst]
    DONE S13, 0x116, 0, 0x0000, 0x3FC0, NW, NW, NW, 0x00, 7
    CASE 14
    PREP cw_all
    fld tword [snan80]
    TO133A
    fnsave [savebuf]                         ; the SNaN and 0x133A saved, then FNINIT
    fld qword [r1_5]                         ; 1.5 in the slot the SNaN was in
    NOPS 8
    frstor [savebuf]                         ; the SNaN, 0x133A and TOP 7 back
    NOPS 8
S14: fst dword [dst]
    DONE S14, 0x116, 1, NW, NW, NW, NW, NW, 0x81, 7
    CASE 15
    PREP cw_133a
    NOPS 8
S15: fst dword [dst]                         ; ST(0) empty
    DONE S15, 0x116, 1, NW, NW, NW, NW, NW, 0xC1, 0
    CASE 16
    PREP cw_133a
    fld qword [r1_5]
    NOPS 8
S16: fst dword [dst]
    DONE S16, 0x116, 0, 0x0000, 0x3FC0, NW, NW, NW, 0x00, 7
    CASE 17
    PREP cw_133a
    fld qword [big]
    NOPS 8
S17: fst dword [dst]
    DONE S17, 0x116, 0, 0x0000, 0x7F80, NW, NW, NW, 0x08, 7
    CASE 18
    PREP cw_133a
    fld qword [tiny]
    NOPS 8
S18: fst dword [dst]
    DONE S18, 0x116, 0, 0x16C2, 0x0001, NW, NW, NW, 0x10, 7
    CASE 19
    PREP cw_133a
    fld qword [inf64]
    NOPS 8
S19: fst dword [dst]
    DONE S19, 0x116, 0, 0x0000, 0x7F80, NW, NW, NW, 0x00, 7
    CASE 20
    PREP cw_133a
    fld qword [qnan64]
    NOPS 8
S20: fst dword [dst]
    DONE S20, 0x116, 0, 0x0000, 0x7FC0, NW, NW, NW, 0x00, 7
    CASE 21
    PREP cw_all
    fld tword [den80]                        ; (no exception for an m80 denormal)
    TO133A
    NOPS 8
S21: fst dword [dst]
    DONE S21, 0x116, 0, 0x0000, 0x0000, NW, NW, NW, 0x10, 7

    mov ax, [errs]
    out OUT_PORT, ax
    mov al, 0x01
    cmp word [errs], 0
    je report
    mov al, 0xFF
report:
    out STATUS_PORT, al
    hlt
    jmp $

; #MF: count, the saved IP and the FPU environment at the first fault, FNCLEX, IRET (more than three
; faults in a case: stop)
fpu_fault:
    push bp
    mov bp, sp
    push ax
    cmp byte [cs:fault_seen], 0
    jne .more
    mov ax, [bp + 2]
    mov [cs:fault_ip], ax
    fnstenv [cs:env_buf]
.more:
    inc byte [cs:fault_seen]
    cmp byte [cs:fault_seen], 4
    jae runaway
    fnclex
    pop ax
    pop bp
    iret
runaway:
    mov ax, 0xDEAD
    out OUT_PORT, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

align 8
big:        dq 1.0e300
tiny:       dq 1.0e-40
r1_5:       dq 1.5
inf64:      dq 0x7FF0000000000000
qnan64:     dq 0x7FF8000000000000
snan80:     dq 0x8000000000000001
            dw 0x7FFF
align 8
den80:      dq 0x0000000000000001
            dw 0x0000
cw_133a:    dw 0x133A
cw_all:     dw 0x037F
align 4
base:       dd 0
align 16
dst:        times 16 db 0
env_buf:    times 16 db 0
savebuf:    times 96 db 0
fault_ip:   dw 0
errs:       dw 0
fault_seen: db 0
