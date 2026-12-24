; p2i_ferr2: FLDCW, FLDENV and FRSTOR in all their forms behind an x87 error (nowait). The words demanded are a real Intel processor's (i5, /dev/kvm).
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODE_BASE   equ 0x00010000
DATA        equ 0x00020000
PTAB        equ 0x00001000              ; the bench's page table (identity, 128 pages)
LDTB        equ 0x0002F000              ; one page; the next one (30000h) is not there
GDT2        equ 0x00031FF8              ; entry 0 at the end of a page that is not there, the others on the next one
RESUME      equ 0x00020400
FARP        equ 0x00020500
%macro DESC 4                   ; base, limit, access byte, flags nibble (G, D/B)
    dw (%2) & 0xFFFF
    dw (%1) & 0xFFFF
    db ((%1) >> 16) & 0xFF
    db %3
    db (((%2) >> 16) & 0x0F) | ((%4) << 4)
    db ((%1) >> 24) & 0xFF
%endmacro
%macro GATE 3                   ; selector, offset, access byte
    dw %2
    dw %1
    db 0
    db %3
    dw 0
%endmacro
align 8
gdt:
    dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, ring 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, ring 0
    DESC LDTB, 0xFFF, 0x82, 0x0             ; 18 LDT, one page
    DESC DATA, 0xFFFFF, 0x93, 0xC           ; 20 data, ring 0, another base
    dq 0                                    ; 28
    GATE 0x08, cgate, 0x8C                  ; 30 386 call gate, ring 0
    DESC DATA, 0xFFFFF, 0x92, 0xC           ; 38 data, not yet accessed
    DESC DATA, 0xFFFFF, 0x13, 0xC           ; 40 data, not present
    DESC DATA, 0xFFFFF, 0x99, 0xC           ; 48 code, execute only
gdt_end:
gdt_desc:
    dw gdt_end - gdt - 1
    dd CODE_BASE + gdt
gdt2_desc:
    dw gdt_end - gdt - 1
    dd GDT2
align 8
idt:
    times 6 dq 0
    GATE 0x08, ud_handler, 0x8E             ; 06 #UD
    times 4 dq 0
    GATE 0x08, np_handler, 0x8E             ; 0B #NP
    GATE 0x08, ss_handler, 0x8E             ; 0C #SS
    GATE 0x08, gp_handler, 0x8E             ; 0D #GP
    GATE 0x08, pf_handler, 0x8E             ; 0E #PF
    times (0x30 - 15) dq 0
    GATE 0x100C, cgate, 0x8E                ; 30 interrupt gate, its target past the LDT's limit
idt_end:
idt_desc:
    dw idt_end - idt - 1
    dd CODE_BASE + idt
cgate:
    iretd
ud_handler:
    push dword 0
    mov eax, 0xFA000006
    jmp short fault
np_handler:
    mov eax, 0xFA00000B
    jmp short fault
ss_handler:
    mov eax, 0xFA00000C
    jmp short fault
gp_handler:
    mov eax, 0xFA00000D
    jmp short fault
pf_handler:
    mov eax, 0xFA00000E
fault:
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    mov eax, cr2
    out DATA_PORT, eax
    mov esp, 0x38000
    jmp dword [ss:RESUME]
%assign CASE 0
%macro BEGIN 0
    %assign CASE CASE + 1
    mov eax, 0xCA000000 + CASE
    out DATA_PORT, eax
    xor eax, eax
    mov cr2, eax
%endmacro
%macro TRY 1+
    mov dword [ss:RESUME], %%next
    %1
%%next:
%endmacro
%macro OUTR 1
    mov eax, %1
    out DATA_PORT, eax
%endmacro
%macro DSDS 0
    mov ax, 0x10
    mov ds, ax
%endmacro
times 0x600 - ($ - $$) db 0x90
start:
    cli
    lgdt [cs:gdt_desc]
    lidt [cs:idt_desc]
    mov esp, 0x38000
    mov ax, 0x10
    mov ds, ax
    mov ss, ax
    mov ax, 0x18
    lldt ax
    mov edi, LDTB                           ; an LDT of null descriptors but the first one
    mov ecx, 1024
    xor eax, eax
    mov ax, 0x10
    mov es, ax
    xor eax, eax
    cld
    rep stosd
; sx_w0: FLDCW, FLDENV, FRSTOR with an error pending (repair ne0w); made by pm47/sw/X/gen_sx.py
; E: 00 fdiv r 0, 01 fdiv m32 0, 02 fdiv m64 0, 03 fidiv m16 0, 04 fidiv m32 0, 05 fdivrp 0, 06 fsqrt -, 07 fadd empty, 08 fld1 full, 09 fld snan32, 0a fld snan64, 0b fist16 inv, 0c fistp32 inv, 0d fistp64 inv, 0e fbstp inv, 0f fcom qnan, 10 fld denorm, 11 fadd denorm64, 12 fadd denorm80, 13 fmul over, 14 fst32 over, 15 fstp64 over, 16 fscale over, 17 fmul under, 18 fst32 under, 19 fdiv inexact, 1a fst32 inexact, 1b fstp64 inexact, 1c fist32 inexact, 1d frndint inexact, 1e fldcw unmasks, 1f fldenv, 20 frstor, 21 fadd none
    jmp near body
V_CNT  equ 0x2A000                          ; the errors that the handler met in this case
V_EIP  equ 0x2A004                          ; the first one's return address,
V_SW   equ 0x2A008                          ; status word
V_CW   equ 0x2A00C                          ; and control word
V_STK  equ 0x2A010
V_ACT  equ 0x2A014
V_SPUR equ 0x2A018                          ; interrupts without an error (cleared before they came)
V_KVM  equ 0x2A01C                          ; 1: no board logic (IN F0h gives ones)
V_E    equ 0x2A020                          ; offsets of the erroring instruction, the following one, the place behind it
V_W    equ 0x2A024
V_A    equ 0x2A028
I_E    equ 0x2A02C
I_W    equ 0x2A030
I_G    equ 0x2A034
I_A    equ 0x2A038
V_ERL  equ 0x2A03C                          ; return addresses in front of the following instruction (an interrupt that came early)
V_FSW  equ 0x2A040
V_FCW  equ 0x2A044
V_POST equ 0x2A04C                          ; (soft board) the case is over
V_DONE equ 0x2A050
DLY    equ 130                              ; clocks from the arming to the interrupt
V_SPT  equ 0x2A048
V_ENV  equ 0x2A080
DST    equ 0x2A100
IMG    equ 0x2A200
IMG2   equ 0x2A300
IDT2   equ 0x2B000
BUF    equ 0x2C000
align 16
h_fp:                                       ; an x87 error: vector 75h (IRQ 13, NE = 0) or 10h (#MF)
    push eax
    push edx
    fnstsw ax
    test al, 0x80
    jz near .none
    inc dword [V_CNT]
    cmp dword [V_CNT], 1
    jne .more
    movzx eax, ax
    mov [V_SW], eax
    fnstcw [V_CW]
    mov eax, [esp + 8]
    mov [V_EIP], eax
    jmp short .act
.more:
    cmp dword [V_CNT], 8
    jae near runaway
.act:
    mov edx, [V_ACT]
    xor eax, eax
    jmp dword [CODE_BASE + .t + edx * 4]
align 4
.t: dd .a0, .a1, .a2, .a3, .a4, .a5
.a0: out 0xF0, al
    fnclex
    jmp near .ret
.a1: fnclex
    out 0xF0, al
    jmp near .ret
.a2: out 0xF0, al
    fninit
    jmp near .ret
.a3: out 0xF0, al                           ; the error stays: IGNNE#
    cmp dword [V_KVM], 0
    je near .ret0
    fnstsw ax                               ; (the real processor has no IGNNE# here: the flag is remembered, the error cleared)
    and eax, 0x7F
    or [V_STK], eax
    fnclex
    jmp near .ret
.a4: cmp dword [V_CNT], 1
    jne near .a0
    fnstenv [V_ENV]
    out 0xF0, al
    fnclex
    fldcw [V_ENV]
    jmp near .ret
.a5: out 0xF0, al
    fnsave [IMG2]
    and word [IMG2 + 4], 0x7F00
    frstor [IMG2]
    jmp near .ret
.none:
    cmp dword [V_KVM], 2
    jne .nk
    cmp dword [V_POST], 0                   ; (soft board: nothing to report: again until the case is over)
    je .ret
    mov dword [V_DONE], 1
    jmp short .ret0
.nk:
    inc dword [V_SPUR]
    inc dword [V_SPT]
    xor eax, eax
    out 0xF0, al
.ret:
    call near arm
.ret0:
    pop edx
    pop eax
    iretd
h_20: iretd
arm:                                        ; (EAX lost)
    cmp dword [V_KVM], 2
    jne .r
    mov eax, 1
    out 0xE8, eax
.r: ret
h_77: inc dword [ss:V_SPT]
    iretd
h_bad:
    mov eax, 0xFA0000FF
    out DATA_PORT, eax
    jmp near runaway.s
runaway:
    mov eax, 0xDEAD0000
    out DATA_PORT, eax
.s: mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp short $
stopall:
    mov eax, 0xFA0000EE
    out DATA_PORT, eax
    jmp near runaway.s

align 16
c_f32:  dd 0x40200000                       ; 2.5
c_z32:  dd 0
c_z64:  dq 0
c_f64:  dq 0x3FFC000000000000               ; 1.75
c_f80:  dq 0xC000000000000000
        dw 0x4000                           ; 3.0
c_i16:  dw 6
c_i32:  dd 12
c_i64:  dq 100
c_bcd:  db 0x34, 0x12, 0, 0, 0, 0, 0, 0, 0, 0
c_zi16: dw 0
c_zi32: dd 0
c_sn32: dd 0x7F800001
c_sn64: dq 0x7FF0000000000001
c_dn32: dd 0x00000400
c_dn64: dq 0x0000000000400000
c_dn80: dq 0x0000000000400000
        dw 0
c_big:  dq 0x8000000000000000
        dw 0x7000                           ; 2^12289
c_bg2:  dq 0x8000000000000000
        dw 0x4400                           ; 2^1025
c_bgi:  dq 0x8000000000000000
        dw 0x4080                           ; 2^129
c_tin:  dq 0x8000000000000000
        dw 0x0800                           ; 2^-14335
c_tn2:  dq 0x8000000000000000
        dw 0x3B00                           ; 2^-1279
c_third: dq 0xAAAAAAAAAAAAAAAB
        dw 0x3FFD                           ; 1/3
c_r15:  dd 0x3FC00000                       ; 1.5
c_qn:   dd 0x7FC00000
c_scl:  dd 0x46800000                       ; 16384
c_scm:  dd 0xC6800000                       ; -16384
c_one:  dd 0x3F800000
c_three: dd 0x40400000
c_a:    dq 0xC000000000000000
        dw 0x3FFF                           ; ST0 1.5
c_b:    dq 0x9000000000000000
        dw 0x4000                           ; ST1 2.25
c_c:    dq 0xA000000000000000
        dw 0x4001                           ; ST2 5.0
c_cwb:  dw 0x0B7F                           ; (every exception masked, to +infinity)
c_cwu:  dw 0x037B                           ; ZE unmasked
c_env:  dd 0xFFFF037B, 0xFFFF1804, 0xFFFFF03F, 0x11111, 0x08, 0x22222, 0x10       ; ZE unmasked and set, TOP 3
c_env2: dd 0xFFFF0F7F, 0xFFFF2800, 0xFFFF03FF, 0x11111, 0x08, 0x22222, 0x10       ; everything masked, TOP 5, no flag
c_e16:  dw 0x0F7F, 0x2800, 0x03FF, 0, 0, 0, 0
align 4

c_i16r: dw 0x0F7F, 0x2000, 0x00FF, 0, 0, 0, 0
        dq 0xE000000000000000
        dw 0x3FFF
        dq 0xF000000000000000
        dw 0x4000
        dq 0x8800000000000000
        dw 0x4001
        dq 0x9900000000000000
        dw 0x4002
        times 40 db 0
c_img:  dd 0xFFFF037B, 0xFFFF2804, 0xFFFF03FF, 0x11111, 0x08, 0x22222, 0x10       ; the same error with registers
        dq 0xC000000000000000
        dw 0x3FFF
        dq 0x9000000000000000
        dw 0x4000
        dq 0xA000000000000000
        dw 0x4001
        times 50 db 0
c_img2: dd 0xFFFF0F7F, 0xFFFF2000, 0xFFFF00FF, 0x11111, 0x08, 0x22222, 0x10       ; no error
        dq 0xE000000000000000
        dw 0x3FFF
        dq 0xF000000000000000
        dw 0x4000
        dq 0x8800000000000000
        dw 0x4001
        dq 0x9900000000000000
        dw 0x4002
        times 40 db 0
pre_0:
    fld dword [CODE_BASE + c_z32]
    fxch st1
pre_0e:
cwe_0: dw 0x037B
err_0:
    fdiv st0, st1
err_0e:
pre_1:
pre_1e:
cwe_1: dw 0x037B
err_1:
    fdiv dword [CODE_BASE + c_z32]
err_1e:
pre_2:
pre_2e:
cwe_2: dw 0x037B
err_2:
    fdiv qword [CODE_BASE + c_z64]
err_2e:
pre_3:
pre_3e:
cwe_3: dw 0x037B
err_3:
    fidiv word [CODE_BASE + c_zi16]
err_3e:
pre_4:
pre_4e:
cwe_4: dw 0x037B
err_4:
    fidiv dword [CODE_BASE + c_zi32]
err_4e:
pre_5:
    fld dword [CODE_BASE + c_z32]
pre_5e:
cwe_5: dw 0x037B
err_5:
    fdivp st1, st0
err_5e:
pre_6:
    fchs
pre_6e:
cwe_6: dw 0x037E
err_6:
    fsqrt
err_6e:
pre_7:
pre_7e:
cwe_7: dw 0x037E
err_7:
    fadd st0, st5
err_7e:
pre_8:
    fld1
    fld1
    fld1
    fld1
    fld1
pre_8e:
cwe_8: dw 0x037E
err_8:
    fld1
err_8e:
pre_9:
pre_9e:
cwe_9: dw 0x037E
err_9:
    fld dword [CODE_BASE + c_sn32]
err_9e:
pre_10:
pre_10e:
cwe_10: dw 0x037E
err_10:
    fld qword [CODE_BASE + c_sn64]
err_10e:
pre_11:
    fld tword [CODE_BASE + c_bgi]
pre_11e:
cwe_11: dw 0x037E
err_11:
    fist word [DST + 32]
err_11e:
pre_12:
    fld tword [CODE_BASE + c_bgi]
pre_12e:
cwe_12: dw 0x037E
err_12:
    fistp dword [DST + 32]
err_12e:
pre_13:
    fld tword [CODE_BASE + c_bgi]
pre_13e:
cwe_13: dw 0x037E
err_13:
    fistp qword [DST + 32]
err_13e:
pre_14:
    fld tword [CODE_BASE + c_bgi]
pre_14e:
cwe_14: dw 0x037E
err_14:
    fbstp tword [DST + 32]
err_14e:
pre_15:
    fld dword [CODE_BASE + c_qn]
pre_15e:
cwe_15: dw 0x037E
err_15:
    fcom st1
err_15e:
pre_16:
pre_16e:
cwe_16: dw 0x037D
err_16:
    fld dword [CODE_BASE + c_dn32]
err_16e:
pre_17:
pre_17e:
cwe_17: dw 0x037D
err_17:
    fadd qword [CODE_BASE + c_dn64]
err_17e:
pre_18:
    fld tword [CODE_BASE + c_dn80]
pre_18e:
cwe_18: dw 0x037D
err_18:
    fadd st1, st0
err_18e:
pre_19:
    fld tword [CODE_BASE + c_big]
pre_19e:
cwe_19: dw 0x0377
err_19:
    fmul st0, st0
err_19e:
pre_20:
    fld tword [CODE_BASE + c_bgi]
pre_20e:
cwe_20: dw 0x0377
err_20:
    fst dword [DST + 32]
err_20e:
pre_21:
    fld tword [CODE_BASE + c_bg2]
pre_21e:
cwe_21: dw 0x0377
err_21:
    fstp qword [DST + 32]
err_21e:
pre_22:
    fld dword [CODE_BASE + c_scl]
    fld tword [CODE_BASE + c_big]
pre_22e:
cwe_22: dw 0x0377
err_22:
    fscale
err_22e:
pre_23:
    fld tword [CODE_BASE + c_tin]
pre_23e:
cwe_23: dw 0x036F
err_23:
    fmul st0, st0
err_23e:
pre_24:
    fld tword [CODE_BASE + c_tn2]
pre_24e:
cwe_24: dw 0x036F
err_24:
    fst dword [DST + 32]
err_24e:
pre_25:
pre_25e:
cwe_25: dw 0x035F
err_25:
    fdiv st0, st1
err_25e:
pre_26:
    fld tword [CODE_BASE + c_third]
pre_26e:
cwe_26: dw 0x035F
err_26:
    fst dword [DST + 32]
err_26e:
pre_27:
    fld tword [CODE_BASE + c_third]
pre_27e:
cwe_27: dw 0x035F
err_27:
    fstp qword [DST + 32]
err_27e:
pre_28:
pre_28e:
cwe_28: dw 0x035F
err_28:
    fist dword [DST + 32]
err_28e:
pre_29:
pre_29e:
cwe_29: dw 0x035F
err_29:
    frndint
err_29e:
pre_30:
    fld dword [CODE_BASE + c_z32]
    fxch st1
    fdiv st0, st1
pre_30e:
cwe_30: dw 0x037F
err_30:
    fldcw word [CODE_BASE + c_cwu]
err_30e:
pre_31:
pre_31e:
cwe_31: dw 0x037F
err_31:
    fldenv [CODE_BASE + c_env]
err_31e:
pre_32:
pre_32e:
cwe_32: dw 0x037F
err_32:
    frstor [CODE_BASE + c_img]
err_32e:
pre_33:
pre_33e:
cwe_33: dw 0x0372
err_33:
    fadd st0, st1
err_33e:
nxt_0:
    fldcw word [CODE_BASE + c_cwb]
nxt_0e:
nxt_1:
    fldcw word [es:CODE_BASE + c_cwu]
nxt_1e:
nxt_2:
    fldenv [CODE_BASE + c_env2]
nxt_2e:
nxt_3:
    frstor [CODE_BASE + c_img2]
nxt_3e:
nxt_4:
    o16 fldenv [CODE_BASE + c_e16]
nxt_4e:
nxt_5:
    o16 frstor [CODE_BASE + c_i16r]
nxt_5e:
gap_0:
gap_0e:
gap_1:
    inc edi
    mov eax, [DST]
    add eax, edi
gap_1e:
align 4
E_TAB:
    dd pre_0, pre_0e - pre_0, cwe_0, err_0, err_0e - err_0
    dd pre_1, pre_1e - pre_1, cwe_1, err_1, err_1e - err_1
    dd pre_2, pre_2e - pre_2, cwe_2, err_2, err_2e - err_2
    dd pre_3, pre_3e - pre_3, cwe_3, err_3, err_3e - err_3
    dd pre_4, pre_4e - pre_4, cwe_4, err_4, err_4e - err_4
    dd pre_5, pre_5e - pre_5, cwe_5, err_5, err_5e - err_5
    dd pre_6, pre_6e - pre_6, cwe_6, err_6, err_6e - err_6
    dd pre_7, pre_7e - pre_7, cwe_7, err_7, err_7e - err_7
    dd pre_8, pre_8e - pre_8, cwe_8, err_8, err_8e - err_8
    dd pre_9, pre_9e - pre_9, cwe_9, err_9, err_9e - err_9
    dd pre_10, pre_10e - pre_10, cwe_10, err_10, err_10e - err_10
    dd pre_11, pre_11e - pre_11, cwe_11, err_11, err_11e - err_11
    dd pre_12, pre_12e - pre_12, cwe_12, err_12, err_12e - err_12
    dd pre_13, pre_13e - pre_13, cwe_13, err_13, err_13e - err_13
    dd pre_14, pre_14e - pre_14, cwe_14, err_14, err_14e - err_14
    dd pre_15, pre_15e - pre_15, cwe_15, err_15, err_15e - err_15
    dd pre_16, pre_16e - pre_16, cwe_16, err_16, err_16e - err_16
    dd pre_17, pre_17e - pre_17, cwe_17, err_17, err_17e - err_17
    dd pre_18, pre_18e - pre_18, cwe_18, err_18, err_18e - err_18
    dd pre_19, pre_19e - pre_19, cwe_19, err_19, err_19e - err_19
    dd pre_20, pre_20e - pre_20, cwe_20, err_20, err_20e - err_20
    dd pre_21, pre_21e - pre_21, cwe_21, err_21, err_21e - err_21
    dd pre_22, pre_22e - pre_22, cwe_22, err_22, err_22e - err_22
    dd pre_23, pre_23e - pre_23, cwe_23, err_23, err_23e - err_23
    dd pre_24, pre_24e - pre_24, cwe_24, err_24, err_24e - err_24
    dd pre_25, pre_25e - pre_25, cwe_25, err_25, err_25e - err_25
    dd pre_26, pre_26e - pre_26, cwe_26, err_26, err_26e - err_26
    dd pre_27, pre_27e - pre_27, cwe_27, err_27, err_27e - err_27
    dd pre_28, pre_28e - pre_28, cwe_28, err_28, err_28e - err_28
    dd pre_29, pre_29e - pre_29, cwe_29, err_29, err_29e - err_29
    dd pre_30, pre_30e - pre_30, cwe_30, err_30, err_30e - err_30
    dd pre_31, pre_31e - pre_31, cwe_31, err_31, err_31e - err_31
    dd pre_32, pre_32e - pre_32, cwe_32, err_32, err_32e - err_32
    dd pre_33, pre_33e - pre_33, cwe_33, err_33, err_33e - err_33
W_TAB:
    dd nxt_0, nxt_0e - nxt_0
    dd nxt_1, nxt_1e - nxt_1
    dd nxt_2, nxt_2e - nxt_2
    dd nxt_3, nxt_3e - nxt_3
    dd nxt_4, nxt_4e - nxt_4
    dd nxt_5, nxt_5e - nxt_5
G_TAB:
    dd gap_0, gap_0e - gap_0
    dd gap_1, gap_1e - gap_1
A_TAB:
    dd 0, 2
NE_ equ 34
NW_ equ 6
NG_ equ 2
NA_ equ 2
align 4
idt2d: dw 0x7F * 8 + 7
    dd IDT2
setg:                                       ; EDI vector, EAX offset
    mov [IDT2 + edi * 8], ax
    mov word [IDT2 + edi * 8 + 2], 8
    mov word [IDT2 + edi * 8 + 4], 0x8E00
    shr eax, 16
    mov [IDT2 + edi * 8 + 6], ax
    ret
%ifdef UDH
h_ud:                                       ; #UD (an encoding that the processor does not know): noted in the memory words, the instruction is left out
    push eax
    mov dword [ss:DST + 60], 0xBAD00006
    mov eax, [ss:V_A]
    mov [esp + 4], eax
    pop eax
    iretd
%endif
cpy:                                        ; [EBX] = a snippet's offset, [EBX + 4] its length -> EDI
    mov esi, [ebx]
    add esi, CODE_BASE
    mov ecx, [ebx + 4]
    rep movsb
    ret
body:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    cld
    mov dword [RESUME], stopall
    mov esi, CODE_BASE + idt
    mov edi, IDT2
    mov ecx, 0x31 * 2
    rep movsd
    mov edi, 0x31
.g: mov eax, h_bad
    call near setg
    inc edi
    cmp edi, 0x80
    jb .g
    mov edi, 0x10
    mov eax, h_fp
    call near setg
    mov edi, 0x75
    mov eax, h_fp
    call near setg
    mov edi, 0x77
    mov eax, h_77
    call near setg
    mov edi, 0x20
    mov eax, h_20
    call near setg
%ifdef UDH
    mov edi, 6
    mov eax, h_ud
    call near setg
%endif
    lidt [CODE_BASE + idt2d]
    xor eax, eax
    mov [V_KVM], eax
    mov [V_ERL], eax
    mov [V_SPT], eax
    in eax, 0xF0
    cmp eax, 0xFFFFFFFF
    jne .nk
    inc dword [V_KVM]
    in eax, 0xFC
    cmp eax, 0xFFFFFFFF
    je .nk
    inc dword [V_KVM]                       ; 2: our bench without the board's logic
    mov eax, 0x75
    out 0xF4, eax
    mov eax, DLY
    out 0xEC, eax
    xor eax, eax
    out 0xF0, eax
.nk:
    mov eax, cr0                            ; NE = 0, MP = 1, EM = TS = 0
    and eax, 0xFFFFFFD1
    or eax, 2
    mov cr0, eax
    xor eax, eax
    mov [I_A], eax
lp_a: mov dword [I_E], 0
lp_e: mov dword [I_W], 0
lp_w: mov dword [I_G], 0
lp_g:
    cli
    mov eax, [I_E]
    shl eax, 8
    or eax, [I_W]
    shl eax, 4
    or eax, [I_G]
    shl eax, 4
    or eax, [I_A]
    or eax, 0xCA000000
    out DATA_PORT, eax
    ; the code
    mov edi, BUF
    imul edx, [I_E], 20
    lea ebx, [CODE_BASE + E_TAB + edx]
    call near cpy
    mov word [edi], 0x2DD9                  ; FLDCW [cwe]
    mov eax, [CODE_BASE + E_TAB + edx + 8]
    add eax, CODE_BASE
    mov [edi + 2], eax
    add edi, 6
    lea eax, [edi - CODE_BASE]
    mov [V_E], eax
    lea ebx, [CODE_BASE + E_TAB + edx + 12]
    call near cpy
    mov edx, [I_G]
    lea ebx, [CODE_BASE + G_TAB + edx * 8]
    call near cpy
    lea eax, [edi - CODE_BASE]
    mov [V_W], eax
    mov edx, [I_W]
    lea ebx, [CODE_BASE + W_TAB + edx * 8]
    call near cpy
    lea eax, [edi - CODE_BASE]
    mov [V_A], eax
    mov byte [edi], 0xE9
    mov eax, post + CODE_BASE - 5
    sub eax, edi
    mov [edi + 1], eax
    ; the state
    xor eax, eax
    mov [V_CNT], eax
    mov [V_EIP], eax
    mov [V_SW], eax
    mov [V_CW], eax
    mov [V_STK], eax
    mov [V_SPUR], eax
    mov edx, [I_A]
    mov eax, [CODE_BASE + A_TAB + edx * 4]
    mov [V_ACT], eax
    mov edi, DST
    mov ecx, 16
    mov eax, 0x11223344
.d: stosd
    add eax, 0x01010101
    loop .d
    mov edi, IMG2
    mov ecx, 27
    xor eax, eax
    rep stosd
    fninit
    fld tword [CODE_BASE + c_c]
    fld tword [CODE_BASE + c_b]
    fld tword [CODE_BASE + c_a]
    xor ebx, ebx
    xor esi, esi
    xor edi, edi
    mov [V_POST], eax
    mov [V_DONE], eax
    call near arm
    mov eax, BUF - CODE_BASE
    sti
    nop
    jmp eax
post:
    fwait
    mov dword [V_POST], 1
    cmp dword [V_KVM], 2
    jne .dr
.ds: cmp dword [V_DONE], 0
    je .ds
    jmp short .k
.dr: in eax, 0xF0                           ; until the board's logic is at rest
    cmp eax, 0xFFFFFFFF
    je .k
    test al, 0x0C
    jnz .dr
.k: cli
    fnstsw [V_FSW]
    fnstcw [V_FCW]
    fnsave [IMG]
    mov eax, [V_EIP]                        ; where the first interrupt was taken: 1 at the following instruction (or in front of it), 2 behind it
    xor edx, edx
    cmp dword [V_CNT], 0
    je .c
    inc edx
    cmp eax, [V_W]
    je .c
    inc edx
    cmp eax, post                           ; (reported by the harness: behind it)
    je .c
    cmp eax, [V_W]
    ja .c
    mov edx, 1                            ; an interrupt in front of the waiting instruction counts as one at it (the bench raises it after a number of clocks: the 486 core has come less far)
    inc dword [V_ERL]
.c: shl edx, 8
    or edx, [V_CNT]
    OUTR edx
    mov eax, [V_CW]
    shl eax, 16
    mov ax, [V_SW]
    out DATA_PORT, eax
    mov ax, [V_FCW]
    shl eax, 16
    mov ax, [V_FSW]
    cmp dword [V_ACT], 3
    jne .n3
    and ax, 0x7F7F
    or al, [V_STK]
.n3: out DATA_PORT, eax
    movzx ebx, word [IMG + 8]               ; the registers that are not empty
    movzx ecx, word [IMG + 4]
    shr ecx, 11
    and ecx, 7
    mov esi, IMG + 28
    mov edi, 8
    xor edx, edx
.r: mov eax, ebx
    push ecx
    add ecx, ecx
    shr eax, cl
    pop ecx
    and eax, 3
    cmp eax, 3
    je .e
    rol edx, 5
    add edx, [esi]
    rol edx, 5
    add edx, [esi + 4]
    movzx eax, word [esi + 8]
    rol edx, 5
    add edx, eax
    jmp short .n
.e: rol edx, 15
    add edx, 0x01234567
.n: add esi, 10
    inc ecx
    and ecx, 7
    dec edi
    jnz .r
    movzx eax, word [IMG + 8]
    or eax, 0x57000000
    out DATA_PORT, eax
    OUTR edx
%ifdef ZENV
    xor eax, eax                            ; (the instruction pointers of an image: not kept by later processors)
    mov [DST + 12], eax
    mov [DST + 16], eax
    mov [DST + 20], eax
    mov [DST + 24], eax
%endif
    mov esi, DST
    mov ecx, 16
    xor edx, edx
.s: rol edx, 5
    add edx, [esi]
    add esi, 4
    dec ecx
    jnz .s
    OUTR edx
    cmp dword [V_ACT], 4
    jne .n4
    mov eax, [V_ENV + 12]                   ; the environment that the handler saw: FIP against the erroring instruction, opcode, operand
    cmp dword [V_CNT], 0
    je .n4
    sub eax, [V_E]
    out DATA_PORT, eax
    mov eax, [V_ENV + 16]
    shr eax, 16
    and eax, 0x7FF
    out DATA_PORT, eax
    mov eax, [V_ENV + 20]
    out DATA_PORT, eax
    mov eax, [V_ENV + 8]
    movzx eax, ax
    out DATA_PORT, eax
.n4:
    inc dword [I_G]
    cmp dword [I_G], NG_
    jb near lp_g
    inc dword [I_W]
    cmp dword [I_W], NW_
    jb near lp_w
    inc dword [I_E]
    cmp dword [I_E], NE_
    jb near lp_e
    inc dword [I_A]
    cmp dword [I_A], NA_
    jb near lp_a
    mov eax, [V_ERL]                        ; (port 80h: in the log only)
    out 0x80, eax
    mov eax, [V_SPT]
    out 0x80, eax
    lidt [cs:idt_desc]

    mov al, 1
    out STATUS_PORT, al
    hlt
