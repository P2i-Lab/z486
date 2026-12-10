; p2i_umxst.asm (P2i Lab, 2026-12-10): x87 stores whose own exception is unmasked, CR0.NE = 1 (#MF), under the
; control words of the C runtimes (0x1332: IM, ZM and OM unmasked; 0x1322: UM too). On a 486 (Intel486 / 387) a
; store with an unmasked IE, OE or UE exception stores nothing and does not pop; the flag and ES are set and #MF
; comes at the next waiting x87 instruction (here the FWAIT; the FNSTSW AX before it does not wait), whose CS:IP the
; handler gets; the handler's FNSTENV shows the store's FIP, FOP and FDP (the last non-control instruction).
; The same stores with no exception, or with UE masked, store their result.
;   1  FST m32 of 1e300 (OE)              2  FSTP m32 of 1e300 (OE, no pop)
;   3  FST m64 of an SNaN (IE)            4  FIST m32 of 1e20 (IE)         5  FISTP m32 of 1e20 (IE, no pop)
;   6  FSTP m80 of an empty ST0 (IE, SF, no pop)
;   7  FST m32 of 1e-40 under 0x1322 (UE)
;   8  FST m32 of 1.5                     9  FST m64 of 1e300              10 FSTP m80 of 2.0 (popped)
;   11 FIST m32 of -7.0                   12 FST m32 of 1e-40 under 0x1332 (UE masked: the denormal, UE set)
; z486 takes these stores on a direct path once every exception is masked; under such control words it ran the
; 80386 routine (through the port cycles) before umx2, and now waits there for the FPU's result: a store that
; would stop falls back to that routine (+p2i_umxst_break: it does not, and waits for ever for its result).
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
    PREP cw_1332
    fld qword [big]
S01: fst dword [dst]                         ; D9 /2: FOP 116h
    DONE S01, 0x116, 1, NW, NW, NW, NW, NW, 0x88, 7
    CASE 2
    PREP cw_1332
    fld qword [big]
S02: fstp dword [dst]                        ; D9 /3: 11Eh
    DONE S02, 0x11E, 1, NW, NW, NW, NW, NW, 0x88, 7
    CASE 3
    PREP cw_all
    fld tword [snan80]                       ; (no exception for an m80 SNaN)
    fnclex
    fldcw word [cw_1332]
S03: fst qword [dst]                         ; DD /2: 516h
    DONE S03, 0x516, 1, NW, NW, NW, NW, NW, 0x81, 7
    CASE 4
    PREP cw_1332
    fld qword [e20]
S04: fist dword [dst]                        ; DB /2: 316h
    DONE S04, 0x316, 1, NW, NW, NW, NW, NW, 0x81, 7
    CASE 5
    PREP cw_1332
    fld qword [e20]
S05: fistp dword [dst]                       ; DB /3: 31Eh
    DONE S05, 0x31E, 1, NW, NW, NW, NW, NW, 0x81, 7
    CASE 6
    PREP cw_1332
S06: fstp tword [dst]                        ; DB /7: 33Eh, ST0 empty
    DONE S06, 0x33E, 1, NW, NW, NW, NW, NW, 0xC1, 0
    CASE 7
    PREP cw_1322
    fld qword [tiny]
S07: fst dword [dst]
    DONE S07, 0x116, 1, NW, NW, NW, NW, NW, 0x90, 7
    CASE 8
    PREP cw_1332
    fld qword [r1_5]
S08: fst dword [dst]
    DONE S08, 0x116, 0, 0x0000, 0x3FC0, NW, NW, NW, 0x00, 7
    CASE 9
    PREP cw_1332
    fld qword [big]
S09: fst qword [dst]
    DONE S09, 0x516, 0, [big], [big + 2], [big + 4], [big + 6], NW, 0x00, 7
    CASE 10
    PREP cw_1332
    fld qword [r2]
S10: fstp tword [dst]
    DONE S10, 0x33E, 0, 0x0000, 0x0000, 0x0000, 0x8000, 0x4000, 0x00, 0
    CASE 11
    PREP cw_1332
    fld qword [r_m7]
S11: fist dword [dst]
    DONE S11, 0x316, 0, 0xFFF9, 0xFFFF, NW, NW, NW, 0x00, 7
    CASE 12
    PREP cw_1332
    fld qword [tiny]
S12: fst dword [dst]
    DONE S12, 0x116, 0, 0x16C2, 0x0001, NW, NW, NW, 0x10, 7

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
e20:        dq 1.0e20
tiny:       dq 1.0e-40
r1_5:       dq 1.5
r2:         dq 2.0
r_m7:       dq -7.0
snan80:     dq 0x8000000000000001
            dw 0x7FFF
cw_1332:    dw 0x1332
cw_1322:    dw 0x1322
cw_all:     dw 0x037F
align 4
base:       dd 0
align 16
dst:        times 16 db 0
env_buf:    times 16 db 0
fault_ip:   dw 0
errs:       dw 0
fault_seen: db 0
