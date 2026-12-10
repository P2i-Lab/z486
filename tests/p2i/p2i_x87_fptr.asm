; p2i_x87_fptr.asm - the x87 instruction and operand pointers and the last opcode (FIP, FCS, FOP, FDP,
; FDS) in the FNSTENV / FNSAVE images, as a 486 keeps them, in real mode, 16-bit protected mode and
; virtual-8086 mode, in the 14-byte (o16) and 28-byte (o32) formats.
;
; The 486 rules checked here (Intel486 / 387 image formats; Linux math-emu, written against a real
; 80486, for the prefix, register-form, FNINIT and FNSAVE rules):
;   - a non-control x87 instruction records FIP = the offset of its first byte (its first prefix),
;     FCS = CS, FOP = {ESC opcode bits 2:0, ModR/M}; a memory form records FDP = the operand offset
;     and FDS = the operand's segment selector (override, DS, or SS for BP-based addresses); a
;     register form records FDP = 0 and FDS = DS (math-emu: "a real 80486 seems to do this");
;   - the control instructions (FNCLEX, FNSTSW, FNSTCW, FLDCW, FNSTENV, FLDENV, FWAIT) leave them;
;   - FNINIT clears them all, and FNSAVE clears them after it has stored them;
;   - FLDENV / FRSTOR load them; storing them again gives back the same fields;
;   - protected mode: o16 = FIP offset, FCS, FDP offset, FDS; o32 = FIP offset, FOP << 16 | FCS,
;     FDP offset, FDS;
;   - real and virtual-8086 mode: linear addresses (selector * 16 + offset): o16 = FIP 15:0,
;     FIP 19:16 << 12 | FOP, FDP 15:0, FDP 19:16 << 12; o32 = FIP 15:0, FIP 31:16 << 12 | FOP,
;     FDP 15:0, FDP 31:16 << 12.
; Reserved fields are not checked. The real-mode register-form cases run with DS = 0, so they do
; not depend on whether a 486 forms the linear FDP from DS or not.
;
; Port E4 at the end: F0F0h, the number of checks done, the number of failures, then per failure
; its case number, the image offset (8000h + offset: the FNSAVE image; 4000h + offset: the image
; taken by the #MF handler), the word read and the word expected. Status E0: 01 when every check
; passes and every check ran, FF otherwise.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
LOGMAX      equ 200         ; failures logged (each: case, offset, read, expected)

SEL_CODE0   equ 0x08        ; USE16 code, base 0x10000
SEL_DATA0   equ 0x10        ; USE16 data, base 0x10000 (the program's own data, through GS)
SEL_STACK0  equ 0x18        ; USE16 stack, base 0x10000
SEL_TSS     equ 0x20
SEL_OPND    equ 0x28        ; USE16 data, base 0x0FF00: [es:opnd + 100h] = linear 10000h + opnd
SEL_DS30    equ 0x30        ; USE16 data, base 0x20000 (DS of the register-form case)
SEL_SS38    equ 0x38        ; USE16 data, base 0x0FE00: [ss:opnd + 200h] = linear 10000h + opnd

VEC_MF      equ 0x10
VEC_EXIT    equ 0x21

%assign NCHK 0

; CHKW off, expected: the word at img + off
%macro CHKW 2
    mov cx, %1
    mov ax, [gs:img + %1]
    mov bx, %2
    call check
%assign NCHK NCHK+1
%endmacro
; CHKS off, expected: the word at sav + off (the FNSAVE image)
%macro CHKS 2
    mov cx, 0x8000 + %1
    mov ax, [gs:sav + %1]
    mov bx, %2
    call check
%assign NCHK NCHK+1
%endmacro
; CHKM off, expected: the word at img2 + off (taken by the #MF handler)
%macro CHKM 2
    mov cx, 0x4000 + %1
    mov ax, [gs:img2 + %1]
    mov bx, %2
    call check
%assign NCHK NCHK+1
%endmacro
%macro CASE 1
    mov word [gs:cur_case], %1
%endmacro

; the four pointer fields of a 16-bit real-mode image: FIP lin 15:0, FIP 19:16 | FOP, FDP 15:0, FDP 19:16
%macro CHK_R16 4
    CHKW 0x06, %1
    CHKW 0x08, %2
    CHKW 0x0A, %3
    CHKW 0x0C, %4
%endmacro
; the same fields of a 32-bit real-mode image (low words of 0C and 14, both words of 10 and 18)
%macro CHK_R32 6
    CHKW 0x0C, %1
    CHKW 0x10, %2
    CHKW 0x12, %3
    CHKW 0x14, %4
    CHKW 0x18, %5
    CHKW 0x1A, %6
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov gs, ax
    mov ss, ax
    mov sp, 0xFFF0
    xor ax, ax
    mov ds, ax                      ; DS = 0 in the real-mode part (see above)
    mov word [gs:nchecks], 0
    mov word [gs:nfail], 0

;------------------------------------------------------------------------------------------------
; Real mode (CS = 1000h)
;------------------------------------------------------------------------------------------------
    ; R1: a memory form with an ES override, 16-bit addressing
    CASE 0x0101
    fninit
    mov ax, 0x0FF0
    mov es, ax
    mov di, opnd + 0x100 - 4
lr1: fld dword [es:di+4]             ; 26 D9 45 04: FOP 145h, FIP = the 26 prefix
    fnstenv [gs:img]
    CHK_R16 lr1, 0x1145, opnd, 0x1000
    CASE 0x0102
    o32 fnstenv [gs:img]
    CHK_R32 lr1, 0x1145, 0x0000, opnd, 0x1000, 0x0000

    ; R2: a BP-based address: SS by default
    CASE 0x0103
    mov ax, 0x0FE0
    mov ss, ax
    mov bp, opnd + 0x200 - 8
lr2: fld qword [bp+8]                ; DD 46 08: FOP 546h
    mov ax, cs
    mov ss, ax
    fnstenv [gs:img]
    CHK_R16 lr2, 0x1546, opnd, 0x1000

    ; R3: a register form after a memory form: FDP 0 (DS = 0)
    CASE 0x0104
lr3: fadd st0, st1                   ; D8 C1: FOP 0C1h
    fnstenv [gs:img]
    CHK_R16 lr3, 0x10C1, 0x0000, 0x0000

    ; R4: the control instructions leave the pointers
    CASE 0x0105
lr4: fld dword [es:di+4]
    fnclex
    fnstsw ax
    fnstcw [gs:tmpw]
    fldcw [gs:tmpw]
    fnstsw [gs:tmpw]
    fwait
    fnstenv [gs:img]
    fnstenv [gs:img]
    CHK_R16 lr4, 0x1145, opnd, 0x1000

    ; R5: FNOP, FENI, FDISI, FSETPM, FINCSTP, FFREE are not control instructions
    CASE 0x0106
lr5: fnop                            ; D9 D0
    fnstenv [gs:img]
    CHK_R16 lr5, 0x11D0, 0x0000, 0x0000
    CASE 0x0107
lr5b: db 0xDB, 0xE0                  ; FNENI
    fnstenv [gs:img]
    CHK_R16 lr5b, 0x13E0, 0x0000, 0x0000
    CASE 0x0108
lr5c: db 0xDB, 0xE1                  ; FNDISI
    fnstenv [gs:img]
    CHK_R16 lr5c, 0x13E1, 0x0000, 0x0000
    CASE 0x0109
lr5d: db 0xDB, 0xE4                  ; FSETPM
    fnstenv [gs:img]
    CHK_R16 lr5d, 0x13E4, 0x0000, 0x0000
    CASE 0x010A
lr5e: fincstp                        ; D9 F7
    fnstenv [gs:img]
    CHK_R16 lr5e, 0x11F7, 0x0000, 0x0000
    CASE 0x010B
lr5f: ffree st7                      ; DD C7
    fnstenv [gs:img]
    CHK_R16 lr5f, 0x15C7, 0x0000, 0x0000

    ; R6: FNINIT clears them
    CASE 0x010C
    fld dword [es:di+4]
    fninit
    fnstenv [gs:img]
    CHK_R16 0, 0, 0, 0
    CASE 0x010D
    o32 fnstenv [gs:img]
    CHK_R32 0, 0, 0, 0, 0, 0

    ; R7: FNSAVE stores them, then clears them; FRSTOR loads them back
    CASE 0x010E
lr7: fld dword [es:di+4]
    fnsave [gs:sav]
    CHKS 0x06, lr7
    CHKS 0x08, 0x1145
    CHKS 0x0A, opnd
    CHKS 0x0C, 0x1000
    CASE 0x010F
    fnstenv [gs:img]
    CHK_R16 0, 0, 0, 0
    CASE 0x0110
    frstor [gs:sav]
    fnstenv [gs:img]
    CHK_R16 lr7, 0x1145, opnd, 0x1000

    ; R8: FLDENV of a 16-bit image, stored again
    CASE 0x0111
    fldenv [gs:env16r]
    fnstenv [gs:img]
    CHKW 0x00, 0x037F
    CHKW 0x02, 0x0000
    CHKW 0x04, 0xFFFF
    CHK_R16 0x1234, 0xA5A5, 0x5678, 0xB000

    ; R9: FLDENV of a 32-bit image, stored again
    CASE 0x0112
    o32 fldenv [gs:env32r]
    o32 fnstenv [gs:img]
    CHKW 0x00, 0x037F
    CHK_R32 0x4321, 0xD5A5, 0x0ABC, 0x6789, 0x5000, 0x0876

    ; R10: two prefixes: FIP is the first one
    CASE 0x0113
    fninit
    xor edi, edi
    mov di, opnd + 0x100 - 4
lr10: fld dword [es:edi+4]           ; 26 67 D9 47 04 (or 67 26 ...): FOP 147h
    fnstenv [gs:img]
    CHK_R16 lr10, 0x1147, opnd, 0x1000
    mov di, opnd + 0x100 - 4

    ; R11: a store (m32, ES override; it stores ST0 = 1.5 back)
    CASE 0x0114
lr11: fst dword [es:di+4]            ; 26 D9 55 04: FOP 155h
    fnstenv [gs:img]
    CHK_R16 lr11, 0x1155, opnd, 0x1000
    ; R12: an arithmetic memory form
    CASE 0x0115
lr12: fadd dword [es:di+4]           ; 26 D8 45 04: FOP 045h
    fnstenv [gs:img]
    CHK_R16 lr12, 0x1045, opnd, 0x1000
    ; R13: an m64 store, BP-based (SS), to scr (opnd + 8)
    CASE 0x0116
    mov ax, 0x0FE0
    mov ss, ax
    mov bp, opnd + 0x200 - 8
lr13: fstp qword [bp+16]             ; DD 5E 10: FOP 55Eh
    mov ax, cs
    mov ss, ax
    fnstenv [gs:img]
    CHK_R16 lr13, 0x155E, scr, 0x1000

;------------------------------------------------------------------------------------------------
; 16-bit protected mode (CS = 08h)
;------------------------------------------------------------------------------------------------
    mov ax, cs
    mov ds, ax
    lgdt [gdt_desc]
    lidt [idt_desc]
    mov eax, cr0
    or  eax, 1
    mov cr0, eax
    jmp SEL_CODE0:pm16_entry

pm16_entry:
    mov ax, SEL_DATA0
    mov ds, ax
    mov gs, ax
    mov ax, SEL_STACK0
    mov ss, ax
    mov sp, 0xFFF0
    mov ax, SEL_OPND
    mov es, ax
    mov di, opnd + 0x100 - 4

    ; P1: a memory form, both formats
    CASE 0x0201
    fninit
p1: fld dword [es:di+4]
    fnstenv [gs:img]
    CHKW 0x06, p1
    CHKW 0x08, SEL_CODE0
    CHKW 0x0A, opnd + 0x100
    CHKW 0x0C, SEL_OPND
    CASE 0x0202
    o32 fnstenv [gs:img]
    CHKW 0x0C, p1
    CHKW 0x0E, 0x0000
    CHKW 0x10, SEL_CODE0
    CHKW 0x12, 0x0145
    CHKW 0x14, opnd + 0x100
    CHKW 0x16, 0x0000
    CHKW 0x18, SEL_OPND

    ; P2: a register form: FDP 0, FDS = DS
    CASE 0x0203
    mov ax, SEL_DS30
    mov ds, ax
p2: fadd st0, st1
    mov ax, SEL_DATA0
    mov ds, ax
    o32 fnstenv [gs:img]
    CHKW 0x0C, p2
    CHKW 0x0E, 0x0000
    CHKW 0x10, SEL_CODE0
    CHKW 0x12, 0x00C1
    CHKW 0x14, 0x0000
    CHKW 0x16, 0x0000
    CHKW 0x18, SEL_DS30
    CASE 0x0204
    fnstenv [gs:img]
    CHKW 0x06, p2
    CHKW 0x08, SEL_CODE0
    CHKW 0x0A, 0x0000
    CHKW 0x0C, SEL_DS30

    ; P3: a BP-based address: FDS = SS
    CASE 0x0205
    mov ax, SEL_SS38
    mov ss, ax
    mov bp, opnd + 0x200 - 8
p3: fld qword [bp+8]
    mov ax, SEL_STACK0
    mov ss, ax
    fnstenv [gs:img]
    CHKW 0x06, p3
    CHKW 0x08, SEL_CODE0
    CHKW 0x0A, opnd + 0x200
    CHKW 0x0C, SEL_SS38

    ; P4: FLDENV of a 32-bit and of a 16-bit image, stored again
    CASE 0x0206
    o32 fldenv [gs:env32p]
    o32 fnstenv [gs:img]
    CHKW 0x00, 0x037F
    CHKW 0x0C, 0x5678
    CHKW 0x0E, 0x1234
    CHKW 0x10, 0x1234
    CHKW 0x12, 0x06C5
    CHKW 0x14, 0xDEF0
    CHKW 0x16, 0x9ABC
    CHKW 0x18, 0x5678
    CASE 0x0207
    fldenv [gs:env16p]
    fnstenv [gs:img]
    CHKW 0x00, 0x037F
    CHKW 0x06, 0x1357
    CHKW 0x08, 0x2468
    CHKW 0x0A, 0x369C
    CHKW 0x0C, 0x48AE

    ; P5: o32 FNSAVE stores them, then clears them; o32 FRSTOR loads them back
    CASE 0x0208
    fninit
p5: fld dword [es:di+4]
    o32 fnsave [gs:sav]
    CHKS 0x0C, p5
    CHKS 0x0E, 0x0000
    CHKS 0x10, SEL_CODE0
    CHKS 0x12, 0x0145
    CHKS 0x14, opnd + 0x100
    CHKS 0x16, 0x0000
    CHKS 0x18, SEL_OPND
    CASE 0x0209
    o32 fnstenv [gs:img]
    CHKW 0x0C, 0
    CHKW 0x0E, 0
    CHKW 0x10, 0
    CHKW 0x12, 0
    CHKW 0x14, 0
    CHKW 0x16, 0
    CHKW 0x18, 0
    CASE 0x020A
    o32 frstor [gs:sav]
    o32 fnstenv [gs:img]
    CHKW 0x0C, p5
    CHKW 0x10, SEL_CODE0
    CHKW 0x12, 0x0145
    CHKW 0x14, opnd + 0x100
    CHKW 0x18, SEL_OPND

    ; P6: #MF (CR0.NE = 1) before a waiting instruction: the handler sees the faulting instruction's
    ; pointers, not the waiting one's; once the handler returns, the waiting one runs and records
    CASE 0x020B
    mov eax, cr0
    or  eax, 0x20
    mov cr0, eax
    fninit
    fldcw [gs:cw_zm]                ; ZE unmasked
    fldz
    fld1
    mov word [gs:mf_count], 0
p6: fdiv st0, st1                   ; 1 / 0: ZE pending
    nop
p6w: fld dword [es:di+4]            ; #MF here, then it runs
    o32 fnstenv [gs:img]
    mov ax, [gs:mf_count]
    mov bx, 1
    mov cx, 0x4000
    call check
%assign NCHK NCHK+1
    CHKM 0x0C, p6
    CHKM 0x10, SEL_CODE0
    CHKM 0x12, 0x00F1
    CHKM 0x14, 0x0000
    CHKM 0x18, SEL_DATA0
    CASE 0x020C
    CHKW 0x0C, p6w
    CHKW 0x12, 0x0145
    CHKW 0x14, opnd + 0x100
    CHKW 0x18, SEL_OPND
    mov eax, cr0
    and eax, ~0x20
    mov cr0, eax
    fninit

    ; P7: a store: FDS = the override's selector
    CASE 0x020D
    fld dword [es:di+4]
p7: fst dword [es:di+4]             ; 26 D9 55 04: FOP 155h
    o32 fnstenv [gs:img]
    CHKW 0x0C, p7
    CHKW 0x10, SEL_CODE0
    CHKW 0x12, 0x0155
    CHKW 0x14, opnd + 0x100
    CHKW 0x18, SEL_OPND
    fninit

;------------------------------------------------------------------------------------------------
; Virtual-8086 mode (CS = 1000h, IOPL 3); INT 21h leaves it
;------------------------------------------------------------------------------------------------
    mov ax, SEL_TSS
    ltr ax
    push dword 0x1000               ; GS
    push dword 0x0000               ; FS
    push dword 0x0000               ; DS
    push dword 0x0FF0               ; ES
    push dword 0x1000               ; SS
    push dword 0xFF00               ; ESP
    push dword 0x00023002           ; EFLAGS: VM, IOPL 3, IF 0
    push dword 0x1000               ; CS
    push dword vm86_entry           ; EIP
    iretd

vm86_entry:
    ; V1: a memory form, both formats
    CASE 0x0301
    fninit
    mov di, opnd + 0x100 - 4
v1: fld dword [es:di+4]
    fnstenv [gs:img]
    CHK_R16 v1, 0x1145, opnd, 0x1000
    CASE 0x0302
    o32 fnstenv [gs:img]
    CHK_R32 v1, 0x1145, 0x0000, opnd, 0x1000, 0x0000

    ; V2: a register form (DS = 0)
    CASE 0x0303
v2: db 0xD8, 0xE0                   ; FSUB ST0, ST0 in its D8 E0 form (NASM writes DC E8): FOP 0E0h
    fnstenv [gs:img]
    CHK_R16 v2, 0x10E0, 0x0000, 0x0000

    ; V3: FLDENV of a 16-bit image, stored again; FNINIT
    CASE 0x0304
    fldenv [gs:env16r]
    fnstenv [gs:img]
    CHK_R16 0x1234, 0xA5A5, 0x5678, 0xB000
    CASE 0x0305
    fninit
    fnstenv [gs:img]
    CHK_R16 0, 0, 0, 0

    int VEC_EXIT

;------------------------------------------------------------------------------------------------
; The end (ring 0, from INT 21h): the report
;------------------------------------------------------------------------------------------------
exit_handler:
    mov ax, SEL_DATA0
    mov ds, ax
    mov gs, ax
    mov dx, DATA_PORT
    mov ax, 0xF0F0
    out dx, ax
    mov ax, [gs:nchecks]
    out dx, ax
    mov ax, [gs:nfail]
    shr ax, 3
    out dx, ax
    xor si, si
.dump:
    cmp si, 8 * LOGMAX
    jae .done
    cmp si, [gs:nfail]
    jae .done
    mov ax, [gs:log + si]
    out dx, ax
    mov ax, [gs:log + si + 2]
    out dx, ax
    mov ax, [gs:log + si + 4]
    out dx, ax
    mov ax, [gs:log + si + 6]
    out dx, ax
    add si, 8
    jmp .dump
.done:
    mov al, 0xFF
    cmp word [gs:nfail], 0
    jne .status
    cmp word [gs:nchecks], NCHK
    jne .status
    mov al, 0x01
.status:
    mov dx, STATUS_PORT
    out dx, al
    hlt
    jmp $

; #MF (16-bit interrupt gate): the image, then FNCLEX
mf_handler:
    o32 fnstenv [gs:img2]
    inc word [gs:mf_count]
    fnclex
    iret

; AX = word read, BX = word expected, CX = where; [gs:cur_case] = the case
check:
    inc word [gs:nchecks]
    cmp ax, bx
    je .ok
    push si
    mov si, [gs:nfail]
    cmp si, 8 * LOGMAX
    jae .full
    push ax
    mov ax, [gs:cur_case]
    mov [gs:log + si], ax
    pop ax
    mov [gs:log + si + 2], cx
    mov [gs:log + si + 4], ax
    mov [gs:log + si + 6], bx
.full:
    add word [gs:nfail], 8
    pop si
.ok:
    ret

;------------------------------------------------------------------------------------------------
; Data
;------------------------------------------------------------------------------------------------
align 8
opnd:   dd 1.5, 0                   ; read as m32 at opnd and as m64 at opnd
scr:    dd 0, 0                     ; written by the m64 store of R13
cw_zm:  dw 0x037B                   ; ZE unmasked
tmpw:   dw 0
cur_case: dw 0
nchecks: dw 0
nfail:  dw 0
mf_count: dw 0

align 4
; 16-bit real-mode image: FIP A1234h, FOP 5A5h, FDP B5678h
env16r: dw 0x037F, 0x0000, 0xFFFF, 0x1234, 0xA5A5, 0x5678, 0xB000
align 4
; 32-bit real-mode image: FIP ABCD4321h, FOP 5A5h, FDP 87656789h
env32r: dd 0xFFFF037F, 0xFFFF0000, 0xFFFFFFFF, 0xFFFF4321, 0x0ABCD5A5, 0xFFFF6789, 0x08765000
align 4
; 32-bit protected image: FIP 1234:12345678h, FOP 6C5h, FDP 5678:9ABCDEF0h
env32p: dd 0xFFFF037F, 0xFFFF0000, 0xFFFFFFFF, 0x12345678, 0x06C51234, 0x9ABCDEF0, 0xFFFF5678
align 4
; 16-bit protected image: FIP 2468:1357h, FDP 48AE:369Ch
env16p: dw 0x037F, 0x0000, 0xFFFF, 0x1357, 0x2468, 0x369C, 0x48AE

align 8
gdt:
    dq 0
    ; 08: USE16 code, base 0x10000, limit 0xFFFF
    dw 0xFFFF, 0x0000
    db 0x01, 10011011b, 00000000b, 0x00
    ; 10: USE16 data, base 0x10000
    dw 0xFFFF, 0x0000
    db 0x01, 10010011b, 00000000b, 0x00
    ; 18: USE16 stack, base 0x10000
    dw 0xFFFF, 0x0000
    db 0x01, 10010011b, 00000000b, 0x00
    ; 20: 32-bit TSS
    dw 0x0067, tss
    db 0x01, 10001001b, 00000000b, 0x00
    ; 28: USE16 data, base 0x0FF00
    dw 0xFFFF, 0xFF00
    db 0x00, 10010011b, 00000000b, 0x00
    ; 30: USE16 data, base 0x20000
    dw 0xFFFF, 0x0000
    db 0x02, 10010011b, 00000000b, 0x00
    ; 38: USE16 data, base 0x0FE00
    dw 0xFFFF, 0xFE00
    db 0x00, 10010011b, 00000000b, 0x00
gdt_end:

gdt_desc:
    dw gdt_end - gdt - 1
    dd gdt + 0x00010000

align 8
idt:
    times VEC_MF dq 0
    ; #MF: 286 (16-bit) interrupt gate, DPL 0
    dw mf_handler, SEL_CODE0
    db 0, 10000110b
    dw 0
    times (VEC_EXIT - VEC_MF - 1) dq 0
    ; INT 21h from virtual-8086 mode: 386 interrupt gate, DPL 3
    dw exit_handler, SEL_CODE0
    db 0, 11101110b
    dw 0
    times (256 - VEC_EXIT - 1) dq 0
idt_end:

idt_desc:
    dw idt_end - idt - 1
    dd idt + 0x00010000

align 4
tss:
    dd 0                    ; +00 backlink
    dd 0xF000               ; +04 ESP0
    dd SEL_STACK0           ; +08 SS0
    times 22 dd 0           ; +0C .. +60
    dw 0                    ; +64 debug trap
    dw 104                  ; +66 I/O map base (no map: limit 67h)

align 16
img:    times 32 dw 0
img2:   times 32 dw 0
sav:    times 64 dw 0
log:    times (4 * LOGMAX) dw 0
