; p2i_ferr1: a DOS program with unmasked x87 exceptions, the BIOS's INT 75h handler and three INT 2 handlers (nowait). The words demanded are a real
; Intel processor's (i5, /dev/kvm).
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
; sx_q: x87 errors as a DOS program meets them: real mode, CR0.NE = 0, control word 1332h, the BIOS's INT 75h (port F0h, two EOIs, INT 2), a run-time library's INT 2, the code that compilers make.
; Three INT 2 handlers: 0 FNCLEX; 1 FNINIT and FLDCW; 2 none (the BIOS's own NMI handler: IRET: the error stays and IGNNE# lets the program go on; the real processor's handler clears it and keeps the flags).
; Words of a case: the errors reported, the first one's return address against the case's marked instruction (0 = there), the status word that the handler saw, control and status word at the end, the results.
    jmp near rm_start
align 4
rm_gdt:  dq 0
         dw 0xFFFF, 0x0000, 0x9300, 0x00CF
rm_gdtr: dw 0x0F
         dd 0x10000 + (rm_gdt - $$)
rm_idtr: dw 0x3FF
         dd 0x2D000
BITS 32
rm_start:
    mov dword [CODE_BASE + gdt + 0x28], 0x0000FFFF
    mov dword [CODE_BASE + gdt + 0x2C], 0x00009B01
    mov dword [CODE_BASE + gdt + 0x40], 0x0000FFFF
    mov dword [CODE_BASE + gdt + 0x44], 0x00009300
    mov edi, 0x2D000                        ; the vectors
    mov ecx, 256
    mov eax, 0x10000000 + h_bad
    rep stosd
    mov dword [0x2D000 + 0x02 * 4], 0x10000000 + h_int2
    mov dword [0x2D000 + 0x10 * 4], 0x10000000 + h_75
    mov dword [0x2D000 + 0x75 * 4], 0x10000000 + h_75
    mov dword [0x2D000 + 0x77 * 4], 0x10000000 + h_iret
    mov dword [0x2D000 + 0x20 * 4], 0x10000000 + h_iret
    jmp dword 0x28:rm_16
BITS 16
rm_16:
    mov ax, 0x40
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    jmp short $ + 2
    and eax, 0x7FFFFFD0                     ; NE = 0
    or al, 2                                ; MP = 1
    mov cr0, eax
    jmp 0x1000:rm_go
D equ 0xE000                                ; the data in the program's own segment (small model)
c_cnt  equ D + 0
c_ip   equ D + 2
c_sw   equ D + 4
c_stk  equ D + 6
c_act  equ D + 8
c_kvm  equ D + 10
c_mark equ D + 12
c_post equ D + 14
c_done equ D + 16
v_cw   equ D + 32
v_cw2  equ D + 34
v_sw   equ D + 36
v_r    equ D + 40
v_q    equ D + 48
v_t    equ D + 56
h_iret: iret
h_bad:
    mov eax, 0xFA0000FF
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
h_75:                                       ; the BIOS
    push ax
    xor al, al
    out 0xF0, al
    mov al, 0x20
    out 0xA0, al
    out 0x20, al
    pop ax
    int 2
    iret
h_int2:                                     ; the run-time library
    push bp
    mov bp, sp
    push ax
    push ds
    mov ax, 0x1000
    mov ds, ax
    fnstsw ax
    test al, 0x80
    jz .none
    inc word [c_cnt]
    cmp word [c_cnt], 40
    jae h_bad
    cmp word [c_cnt], 1
    jne .m
    mov [c_sw], ax
    mov ax, [bp + 8]                        ; IP under the BIOS's frame
    mov [c_ip], ax
.m: cmp word [c_act], 1
    je .i
    cmp word [c_act], 2
    je .n
    fnclex
    jmp short .arm
.i: fninit
    fldcw [v_cw]
    jmp short .arm
.n: cmp word [c_kvm], 0
    je .r                                   ; the board's IGNNE#
    fnstsw ax
    and ax, 0x7F
    or [c_stk], ax
    fnclex
    jmp short .arm
.none:
    cmp word [c_kvm], 2
    jne .r
    cmp word [c_post], 0
    je .arm
    mov word [c_done], 1
    jmp short .r
.arm:
    call word arm
.r: pop ds
    pop ax
    pop bp
    iret
arm:
    cmp word [c_kvm], 2
    jne .r
    mov eax, 1
    out 0xE8, eax
.r: ret
align 4
d_1:   dq 0x3FF0000000000000
d_0:   dq 0
d_n:   dq 0xC008000000000000                ; -3
d_big: dq 0x7FE0000000000000
d_nan: dq 0x7FF8000000000000
d_3:   dq 0x4008000000000000
d_den: dq 0x0000000000000001
d_sma: dq 0x0020000000000000
s_nan: dd 0x7F800001
w_0:   dw 0
w_7:   dw 7
rm_go:
    mov ax, 0x1000
    mov ds, ax
    mov es, ax
    xor bx, bx
    mov ss, bx
    mov sp, 0x7E00
    o32 lidt [rm_idtr]
    xor bx, bx
    in eax, 0xF0
    cmp eax, 0xFFFFFFFF
    jne .o
    inc bx
    in eax, 0xFC
    cmp eax, 0xFFFFFFFF
    je .o
    inc bx
    mov eax, 0x75
    out 0xF4, eax
    mov eax, 130
    out 0xEC, eax
    xor eax, eax
    out 0xF0, eax
.o: mov [c_kvm], bx
%macro C 1                                  ; begin a case: %1 = the marked instruction's label
    movzx eax, word [c_act]                 ; (14 cases for each handler)
    imul eax, eax, 14
    add eax, 0xCA000000 + CASE
    out DATA_PORT, eax
%assign CASE CASE + 1
    mov word [c_mark], %1
    call word prep
%endmacro
%macro E 0
    call word fin
%endmacro
    jmp near main
prep:
    cli
    push es
    push cs
    pop es
    mov di, D
    xor ax, ax
    mov cx, 4
    rep stosw                               ; count, IP, SW, flags kept
    mov [c_post], ax
    mov [c_done], ax
    mov di, v_cw
    mov cx, 20
    mov ax, 0x5A5A
    rep stosw
    pop es
    fninit
    mov word [v_cw], 0x1332
    fldcw [v_cw]
    call word arm
    sti
    ret
fin:
    fwait
    mov word [c_post], 1
    cmp word [c_kvm], 2
    jne .b
.w: cmp word [c_done], 0
    je .w
    jmp short .k
.b: in eax, 0xF0
    cmp eax, 0xFFFFFFFF
    je .k
    test al, 0x0C
    jnz .b
.k: cli
    fnstcw [v_t + 12]
    fnstsw [v_t + 14]
    mov ax, [v_t + 14]
    cmp word [c_act], 2
    jne .n
    and ax, 0x7F7F
    or ax, [c_stk]
.n: and ax, 0xBAFF
    mov [v_t + 14], ax
    movzx eax, word [c_cnt]
    out DATA_PORT, eax
    xor eax, eax
    cmp word [c_cnt], 0
    je .z
    mov ax, [c_ip]
    sub ax, [c_mark]
.z: out DATA_PORT, eax
    movzx eax, word [c_sw]
    and ax, 0xBAFF
    out DATA_PORT, eax
    mov eax, [v_t + 12]
    out DATA_PORT, eax
    mov eax, [v_r]
    out DATA_PORT, eax
    mov eax, [v_r + 4]
    out DATA_PORT, eax
    mov eax, [v_q]
    out DATA_PORT, eax
    mov eax, [v_q + 4]
    out DATA_PORT, eax
    fnclex
    ret
%assign CASE 0
main:
    mov word [c_act], 0
next_act:
%assign CASE 0
    ; x / 0 stored
    C .m1
    fld qword [d_1]
    fdiv qword [d_0]
.m1: fstp qword [v_r]
    fwait
    E
    ; the product overflows as it is stored
    C .m2
    fld qword [d_big]
    fmul qword [d_big]
    fstp qword [v_r]
.m2: fwait
    fld qword [d_3]
    fstp qword [v_q]
    E
    ; sqrt(-3)
    C .m3
    fld qword [d_n]
    fsqrt
.m3: fstp qword [v_r]
    fwait
    E
    ; a long made of a number too large (_ftol): FISTP raises the error, FLDCW stands behind it
    C .m4
    fld qword [d_big]
    fstcw [v_cw]
    fwait
    mov ax, [v_cw]
    or ah, 0x0C
    mov [v_cw2], ax
    fldcw [v_cw2]
    fistp qword [v_q]
.m4: fldcw [v_cw]
    mov eax, [v_q]
    mov edx, [v_q + 4]
    E
    ; the same with a word that masks everything (a library's « no errors » section)
    C .m5
    fld qword [d_1]
    fdiv qword [d_0]
    mov word [v_cw2], 0x137F
.m5: fldcw [v_cw2]
    fld qword [d_3]
    fstp qword [v_q]
    fnclex
    fldcw [v_cw]
    E
    ; a comparison with a NaN
    C .m6
    fld qword [d_nan]
    fcomp qword [d_1]
.m6: fstsw [v_sw]
    fwait
    mov ax, [v_sw]
    and eax, 0x3800
    mov [v_q], eax
    E
    ; integers
    C .m7
    fild word [w_7]
    fidiv word [w_0]
.m7: fistp word [v_q]
    fwait
    E
    ; 0 / 0 on the stack, FDIVP
    C .m8
    fldz
    fldz
    fdivp st1, st0
.m8: fstp qword [v_r]
    fwait
    E
    ; ln(0)
    C .m9
    fldln2
    fldz
    fyl2x
.m9: fstp qword [v_r]
    fwait
    E
    ; a denormal operand, an underflow: masked in 1332h but for the denormal's own bit
    C .m10
    fld qword [d_sma]
    fmul qword [d_sma]
    fstp qword [v_r]
.m10: fwait
    fld qword [d_den]
    fstp qword [v_q]
    fwait
    E
    ; a signalling NaN loaded
    C .m11
    fld dword [s_nan]
.m11: fstp qword [v_r]
    fwait
    E
    ; twelve errors in a loop, integer instructions between them
    C .m12
    mov cx, 12
    xor si, si
.l12:
    fld qword [d_1]
    fdiv qword [d_0]
    add si, cx
    mov ax, si
    imul ax, ax, 7
.m12: fstp qword [v_r]
    dec cx
    jnz .l12
    mov [v_q], si
    E
    ; an error that nobody waits for: the program ends without another x87 instruction (the harness's FWAIT)
    C .m13
    fld qword [d_1]
    fdiv qword [d_0]
    mov eax, 0x1234
    mov [v_q], eax
.m13:
    E
    ; the emulator's way: FWAIT in front of every instruction
    C .m14
    fwait
    fld qword [d_1]
    fwait
    fdiv qword [d_0]
.m14: fwait
    fstp qword [v_r]
    fwait
    E
    inc word [c_act]
    cmp word [c_act], 3
    jb near next_act

    mov al, 1
    out STATUS_PORT, al
    hlt
