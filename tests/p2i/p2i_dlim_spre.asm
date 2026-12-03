; p2i_dlim_spre.asm - P2i Lab: real mode, the L1 on: p2i_dlim_cold's cases behind a store. A
; direct store, a direct load from a line that is not in the data cache, then a read past the 64 KB
; segment limit right behind it. The load probes beside the store and misses in the store's first
; S_SPRE cycle, where the younger read issues (spre2): the older token takes z486's replay slot and
; the younger one its second place (spre3, data_access.sv), whose limit check is captured in its
; first cycle and raised only once it reaches EX, after the older load's line fill. A 386 / 486
; raises interrupt 13 when any byte of a data operand lies past offset FFFFh, 12 for an SS-based
; operand, with the instruction's IP pushed; the older load completes first (BX is written), and
; so does the store (its word is read back). Each case's load reads a line of its own that nothing
; read before (the L1 does not allocate on a write). A word at FFFEh and a byte at FFFFh fit
; (cases 3 and 5).
; Per case (port E4): the case number, the vector taken (0 none, 12, 13), the pushed IP (0 when
; none), the low word of AX after the case (7777h = unchanged), the low word of BX, the stored
; word read back, then the five expected values. A mismatch counts; status E0: 01 when every case
; matches, FFh otherwise.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
SEGD        equ 0x3000          ; the data segment of the cases
SEGS        equ 0x4000          ; the stack segment of case 2
STW         equ 0x9000          ; the stored word's offset in SEGD (a line of its own)

; CASE_BEGIN n, expected vector, the label of the instruction expected to fault (0: none),
; expected AX, expected BX, the offset of the first load's line; then the case's instructions,
; CASE_END n
%macro CASE_BEGIN 6
    mov word [cno], %1
    mov word [vec], 0
    mov word [fip], 0
    mov word [resume], case_end_%1
    mov word [e_vec], %2
    mov word [e_ip], %3
    mov word [e_r1], %4
    mov word [e_r2], %5
    mov word [e_st], 0xC000 + %1
    mov eax, 0x77777777
    mov ebx, 0x77777777
    mov ecx, 0x00010000
    mov dx, SEGD
    mov ds, dx
    mov si, 0xFFFF
    mov di, %6
    mov bp, 0xFFFF
    mov dx, 0xC000 + %1
    nop
    nop
%endmacro
%macro CASE_END 1
case_end_%1:
    mov dx, SEGD
    mov ds, dx
    mov dx, [STW]
    mov cx, cs
    mov ds, cx
    mov ss, cx
    mov sp, 0x7F00
    mov [st], dx
    mov [r1], ax
    mov [r2], bx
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
    mov word [es:12 * 4], int12
    mov [es:12 * 4 + 2], cs
    mov word [es:13 * 4], int13
    mov [es:13 * 4 + 2], cs
    mov word [errs], 0
    ; the bytes at the segment ends, the first ones of the next 64 KB (a read that did not fault
    ; would take them), and the words of the first loads' lines
    mov ax, SEGD
    mov es, ax
    mov dword [es:0xFFFC], 0x44332211
    mov word [es:0x8000], 0x1111
    mov word [es:0x8040], 0x2222
    mov word [es:0x8080], 0x3333
    mov word [es:0x80C0], 0x4444
    mov word [es:0x8100], 0x5555
    mov word [es:0x8140], 0x6666
    mov word [es:0x8180], 0x0101
    mov word [es:0x81C0], 0x9999
    mov word [es:STW], 0
    mov ax, SEGD + 0x1000
    mov es, ax
    mov dword [es:0x0000], 0x88776655
    mov ax, SEGS
    mov es, ax
    mov word [es:0xFFFE], 0x9A9A
    mov byte [es:0xFFFF], 0x9B
    mov ax, SEGS + 0x1000
    mov es, ax
    mov word [es:0x0000], 0xBCBC
    ; warm-up reads: the line DS:FFF0-FFFF (the younger loads') and the stored word's line in the
    ; data cache, so that the store takes the direct port and the younger load hits
    mov dx, SEGD
    mov ds, dx
    mov ax, [0xFFFC]
    mov ax, [STW]
    mov dx, SEGS
    mov ds, dx
    mov ax, [0xFFFC]
    mov dx, cs
    mov ds, dx

    ; 1: a store, a load that misses, a word across FFFFh: BX is written, AX is not, interrupt 13
    CASE_BEGIN 1, 13, f1, 0x7777, 0x1111, 0x8000
    mov [STW], dx
    mov bx, [di]
f1: mov ax, [si]
    CASE_END 1
    ; 2: an SS-based word across FFFFh: interrupt 12
    CASE_BEGIN 2, 12, f2, 0x7777, 0x2222, 0x8040
    mov cx, SEGS
    mov ss, cx
    nop
    mov [STW], dx
    mov bx, [di]
f2: mov ax, [bp]
    CASE_END 2
    ; 3: a word at FFFEh (it fits): both registers are written
    CASE_BEGIN 3, 0, 0, 0x4433, 0x3333, 0x8080
    mov [STW], dx
    mov bx, [di]
    mov ax, [si - 1]
    CASE_END 3
    ; 4: an ALU read across FFFFh
    CASE_BEGIN 4, 13, f4, 0x7777, 0x4444, 0x80C0
    mov [STW], dx
    mov bx, [di]
f4: add ax, [si]
    CASE_END 4
    ; 5: a byte at FFFFh (it fits)
    CASE_BEGIN 5, 0, 0, 0x7744, 0x5555, 0x8100
    mov [STW], dx
    mov bx, [di]
    mov al, [si]
    CASE_END 5
    ; 6: a 32-bit address past FFFFh (ECX = 10000h)
    CASE_BEGIN 6, 13, f6, 0x7777, 0x6666, 0x8140
    mov [STW], dx
    mov bx, [di]
f6: mov ax, [ecx]
    CASE_END 6
    ; 7: an ALU read misses first (BX = 7777h + 0101h), then a word across FFFFh
    CASE_BEGIN 7, 13, f7, 0x7777, 0x7878, 0x8180
    mov [STW], dx
    add bx, [di]
f7: mov ax, [si]
    CASE_END 7
    ; 8: CMP across FFFFh
    CASE_BEGIN 8, 13, f8, 0x7777, 0x9999, 0x81C0
    mov [STW], dx
    mov bx, [di]
f8: cmp ax, [si]
    CASE_END 8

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

; interrupts 12 / 13: record the vector and the pushed IP, resume after the case (CASE_END drops
; the frame)
int12:
    mov word [cs:vec], 12
    jmp short int_common
int13:
    mov word [cs:vec], 13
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
    out dx, ax
    mov ax, [r1]
    out dx, ax
    mov ax, [r2]
    out dx, ax
    mov ax, [st]
    out dx, ax
    mov ax, [e_vec]
    out dx, ax
    mov ax, [e_ip]
    out dx, ax
    mov ax, [e_r1]
    out dx, ax
    mov ax, [e_r2]
    out dx, ax
    mov ax, [e_st]
    out dx, ax
    mov ax, [vec]
    cmp ax, [e_vec]
    jne .bad
    mov ax, [fip]
    cmp ax, [e_ip]
    jne .bad
    mov ax, [r1]
    cmp ax, [e_r1]
    jne .bad
    mov ax, [r2]
    cmp ax, [e_r2]
    jne .bad
    mov ax, [st]
    cmp ax, [e_st]
    jne .bad
    ret
.bad:
    inc word [errs]
    ret

align 2
errs:   dw 0
cno:    dw 0
vec:    dw 0
fip:    dw 0
resume: dw 0
r1:     dw 0
r2:     dw 0
st:     dw 0
e_vec:  dw 0
e_ip:   dw 0
e_r1:   dw 0
e_r2:   dw 0
e_st:   dw 0
