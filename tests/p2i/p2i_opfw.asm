; p2i_opfw.asm - P2i Lab: a load's data read by the instruction right behind it, where the load runs on microcode words
;
; Most loads go straight from the cache into their register. Two kinds keep the microcode's words: MOV AL/AX/EAX from a
; moffs address without a flat data segment (real mode, 16-bit Windows code) and POP near the bottom of a 16-bit stack.
; The next instruction issues beside their last word, before the register is written: it must find the load's bytes in
; every form in which it can read the register (data_unit.sv: OPR_R in the operand trees, the shifter, the captures).
; Every case runs twice, the second time with the load far enough ahead, and the registers, the flags, the memory
; operand and the top of the stack must be the same.
; Port E4: 1, the number of cases run, the number of errors, the first error (round << 16 | case). Port E0: 01 = passed.

BITS 16
org 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
DSEG   equ 0x2000
SSEG   equ 0x3000
MVAL   equ 0x0120                       ; the moffs operand
MEM1   equ 0x0140                       ; a memory operand
ROUNDS equ 8
%assign cn 0

; %1 the load, %2 the instruction behind it
%macro CASE 2+
%assign cn cn+1
    mov word [cs:casen], cn
    call setr
    mov sp, 8
    %1
    %2
    call savea
    call setr
    mov sp, 8
    %1
    nop
    nop
    nop
    nop
    nop
    nop
    %2
    call saveb
%endmacro

start:
    cli
    cld
    mov ax, DSEG
    mov ds, ax
    mov ax, SSEG
    mov ss, ax
    mov sp, 0x100
    xor eax, eax
    mov [cs:n_run], eax
    mov [cs:n_err], eax
    mov [cs:first], eax
    mov [cs:round], ax
next_round:

; readers of AL, AX, EAX behind %1, a load of the accumulator
%macro READERS 1
    CASE {%1}, mov bx, ax
    CASE {%1}, mov ebx, eax
    CASE {%1}, mov bl, al
    CASE {%1}, mov bl, ah
    CASE {%1}, mov ah, al
    CASE {%1}, add ax, bx
    CASE {%1}, add bx, ax
    CASE {%1}, add eax, ebx
    CASE {%1}, add ebx, eax
    CASE {%1}, add al, bl
    CASE {%1}, add ah, bl
    CASE {%1}, add bl, ah
    CASE {%1}, adc eax, ebx
    CASE {%1}, sbb bx, ax
    CASE {%1}, cmp ax, bx
    CASE {%1}, cmp bx, ax
    CASE {%1}, test al, ah
    CASE {%1}, inc ax
    CASE {%1}, inc eax
    CASE {%1}, dec al
    CASE {%1}, neg ax
    CASE {%1}, not ah
    CASE {%1}, add ax, 0x1234
    CASE {%1}, and al, 0x0F
    CASE {%1}, cmp ah, 0x55
    CASE {%1}, xor eax, 0x12345678
    CASE {%1}, shl ax, 3
    CASE {%1}, shr eax, 5
    CASE {%1}, sar ah, 1
    CASE {%1}, rol al, 4
    CASE {%1}, rcr ax, 1
    CASE {%1}, shl eax, cl
    CASE {%1}, ror ah, cl
    CASE {%1}, shld bx, ax, 5
    CASE {%1}, shrd ax, bx, 7
    CASE {%1}, shld eax, ebx, cl
    CASE {%1}, shrd ebx, eax, cl
    CASE {%1}, movzx ebx, al
    CASE {%1}, movzx ebx, ah
    CASE {%1}, movsx bx, al
    CASE {%1}, movsx ebx, ax
    CASE {%1}, mov [bp+MEM1], ax
    CASE {%1}, mov [ds:MEM1+0], bx
    CASE {%1}, mov [si+MEM1], ax
    CASE {%1}, mov [si+MEM1], al
    CASE {%1}, mov [si+MEM1], ah
    CASE {%1}, mov [si+MEM1], eax
    CASE {%1}, add ax, [si+MEM1]
    CASE {%1}, add eax, [si+MEM1]
    CASE {%1}, add al, [si+MEM1]
    CASE {%1}, add ah, [si+MEM1]
    CASE {%1}, cmp ax, [si+MEM1]
    CASE {%1}, cmp [si+MEM1], ax
    CASE {%1}, test [si+MEM1], al
    CASE {%1}, add [si+MEM1], ax
    CASE {%1}, xor [si+MEM1], ah
    CASE {%1}, sub [si+MEM1], eax
    CASE {%1}, push ax
    CASE {%1}, push eax
    CASE {%1}, mov al, [si+MEM1]
    CASE {%1}, mov ah, [si+MEM1]
    CASE {%1}, mov ax, [si+MEM1]
    CASE {%1}, movzx ebx, byte [si+MEM1]
    CASE {%1}, mov al, 0x5A
    CASE {%1}, mov ah, 0xA5
    CASE {%1}, mov ax, 0x7E81
    CASE {%1}, mov al, bl
    CASE {%1}, xchg ax, bx
    CASE {%1}, cbw
    CASE {%1}, cwd
    CASE {%1}, mul bx
    CASE {%1}, imul bx, ax
%endmacro
    READERS {mov al, [MVAL]}
    READERS {mov ax, [MVAL]}
    READERS {mov eax, [MVAL]}
; the same for a popped register: %1 its 16-bit name, %2 its 32-bit name
%macro POPS 2
    CASE {pop %1}, mov dx, %1
    CASE {pop %2}, mov edx, %2
    CASE {pop %1}, add %1, ax
    CASE {pop %2}, add eax, %2
    CASE {pop %1}, sub %2, eax
    CASE {pop %2}, inc %1
    CASE {pop %1}, cmp %2, 0x12345678
    CASE {pop %1}, shl %2, 3
    CASE {pop %2}, shr %1, 1
    CASE {pop %2}, shld %2, eax, 9
    CASE {pop %1}, shrd eax, %2, cl
    CASE {pop %1}, push %2
    CASE {pop %2}, push %1
    CASE {pop %2}, mov [MEM1], %2
    CASE {pop %1}, add %1, [si+MEM1]
    CASE {pop %2}, movzx edx, %1
    CASE {pop %1}, mov dx, [%1+MEM1]
%endmacro
    POPS bx, ebx
    POPS di, edi
    POPS bp, ebp
    POPS si, esi
    CASE {pop cx}, shl eax, cl
    CASE {pop ecx}, sar bx, cl
    CASE {pop cx}, shld eax, ebx, cl
    CASE {pop cx}, mov bl, ch
    CASE {pop ecx}, add ch, cl
    CASE {pop cx}, mov [si+MEM1], ch
    CASE {pop ecx}, loop $+2
    CASE {pop dx}, mov bh, dh
    CASE {pop edx}, cmp dh, dl
    CASE {pop dx}, shl dh, 2
    CASE {pop edx}, movsx ebx, dh
    CASE {pop sp}, mov bx, sp
    CASE {pop esp}, mov ebx, esp

    inc word [cs:round]
    cmp word [cs:round], ROUNDS
    jae over
    jmp next_round
over:
    mov sp, 0x100
    mov dx, DATA_PORT
    mov eax, 1
    out dx, eax
    mov eax, [cs:n_run]
    out dx, eax
    mov eax, [cs:n_err]
    out dx, eax
    mov eax, [cs:first]
    out dx, eax
    cmp dword [cs:n_err], 1
    sbb al, al
    and al, 2
    dec al                              ; no error: 1, else FFh
    out STATUS_PORT, al
    hlt

; the registers, the memory operands and CF of this round; the stack pointer comes after it
setr:
    mov sp, 0x100
    mov si, [cs:round]
    shl si, 6
    mov eax, [cs:si+table+40]
    mov [MVAL], eax
    mov eax, [cs:si+table+44]
    mov [MEM1], eax
    mov eax, [cs:si+table+48]
    mov [ss:8], eax
    mov dword [ss:4], 0xCCCC3333
    mov dword [ss:12], 0x77777777
    mov eax, [cs:si+table+0]
    mov ebx, [cs:si+table+4]
    mov ecx, [cs:si+table+8]
    mov edx, [cs:si+table+12]
    mov edi, [cs:si+table+20]
    mov ebp, [cs:si+table+24]
    sub esi, esi                        ; every flag defined, then CF
    bt word [cs:round], 0
    mov sp, 0xFE
    ret

%macro SAVE 1
    pop word [cs:retv]
    mov [cs:%1+0], eax
    mov [cs:%1+4], ebx
    mov [cs:%1+8], ecx
    mov [cs:%1+12], edx
    mov [cs:%1+16], esi
    mov [cs:%1+20], edi
    mov [cs:%1+24], ebp
    lahf
    seto al
    mov [cs:%1+28], ax
    mov [cs:%1+30], sp
    mov bx, sp
    and bx, 15
    mov eax, [ss:bx]
    mov [cs:%1+32], eax
    mov eax, [MEM1]
    mov [cs:%1+36], eax
    mov sp, 0x100
%endmacro
savea:
    SAVE resa
    jmp word [cs:retv]
saveb:
    SAVE resb
    inc dword [cs:n_run]
    xor bx, bx
.next:
    mov eax, [cs:bx+resa]
    cmp eax, [cs:bx+resb]
    jne .bad
    add bx, 4
    cmp bx, 40
    jb .next
    jmp word [cs:retv]
.bad:
    cmp dword [cs:n_err], 0
    jne .count
    mov ax, [cs:casen]
    mov [cs:first], ax
    mov ax, [cs:round]
    mov [cs:first+2], ax
.count:
    inc dword [cs:n_err]
    jmp word [cs:retv]

align 4
n_run: dd 0
n_err: dd 0
first: dd 0
round: dw 0
casen: dw 0
retv:  dw 0
       dw 0
resa:  times 10 dd 0
resb:  times 10 dd 0
align 4
; EAX EBX ECX EDX (ESI) EDI EBP .. .. .. the moffs operand, the memory operand, the popped value
table:
%macro ROW 9
    dd %1, %2, %3, %4, 0, %5, %6, 0, 0, 0, %7, %8, %9, 0, 0, 0
%endmacro
    ROW 0x89ABCDEF, 0x01234567, 0x00000003, 0x5555AAAA, 0x0F1E2D3C, 0x00000010, 0x7F80C1B2, 0x11223344, 0x0000C0D9
    ROW 0x00000000, 0xFFFFFFFF, 0x0000000F, 0x00010002, 0x80000001, 0x00000020, 0x8000FF80, 0xFFFFFFFF, 0x00000002
    ROW 0xFFFFFFFF, 0x00000001, 0x00000011, 0x12348765, 0x7FFFFFFF, 0x00000000, 0x00010000, 0x00000001, 0x0000FFFF
    ROW 0x13579BDF, 0x2468ACE0, 0x0000001F, 0xDEADBEEF, 0xCAFEBABE, 0x00000004, 0x12345678, 0x0000FFFF, 0x000080FF
    ROW 0x80808080, 0x7F7F7F7F, 0x00000001, 0x00FF00FF, 0x01010101, 0x00000008, 0xA5A5A5A5, 0x5A5A5A5A, 0x00007F01
    ROW 0x0000FFFF, 0xFFFF0000, 0x00000007, 0x0F0F0F0F, 0x33333333, 0x0000000C, 0xFFFF0001, 0x80000000, 0x00000100
    ROW 0x7FFFFFFF, 0x80000000, 0x00000018, 0x89898989, 0x9999AAAA, 0x00000014, 0x00FF7F00, 0x7FFFFFFF, 0x00001234
    ROW 0x55AA55AA, 0xAA55AA55, 0x00000009, 0x31415926, 0x27182818, 0x00000018, 0xC3D2E1F0, 0x9ABCDEF0, 0x00003FFE
