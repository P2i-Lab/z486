; p2i_shj.asm (P2i Lab, 2026-12-20): a conditional jump right behind a shift or a rotate. In the Fast core it takes its own step on
; the flags that the shift gives one clock late (shj, hardwired_control.sv); before, it ran its microcode.
; Every form below (seven operations, three sizes, by 1, by an immediate, by CL; SHLD / SHRD; memory operands) with each of the
; sixteen conditions: the way the jump goes against SETcc behind the same shift and two NOPs. What stands behind the jump reads the
; shifted register and the carry at once (ADC on the way through, LEA at the target): a hash of it all for each pass.
; The passes: values, counts (0 and 32 among them: no flag changes) and the flags before the shift.
; Port E4: the hash of each pass, at the end the number of jumps checked; after a failure: FA11FA11, the number of the case, the
; pass, taken or not. Status port E0: 01 pass, FF fail. +p2i_shj_off gives the same words; +p2i_shj_break=1 must fail.
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
VAR   equ 0x00030000
V_T   equ VAR + 0x00                    ; the jump was taken
V_R   equ VAR + 0x04                    ; what SETcc says
V_M   equ VAR + 0x08                    ; the memory operand
V_C   equ VAR + 0x10                    ; the case's number
V_N   equ VAR + 0x14                    ; jumps checked
V_P   equ VAR + 0x18                    ; the pass
V_H   equ VAR + 0x1C                    ; the hash

start:
    mov esp, 0x0000F000
    cld
    xor eax, eax
    mov [V_N], eax
    mov [V_P], eax
    mov dword [V_H], 0x12345678
pass:
    mov eax, [V_P]
    mov ecx, eax
    and ecx, 15
    mov esi, [0x00010000 + vals + ecx * 4]          ; the value
    lea edi, [esi * 2 + esi + 0x1357]               ; the second operand of SHLD / SHRD
    mov ecx, eax
    xor edx, edx
    mov ebx, 11
    div ebx
    mov ecx, [0x00010000 + cnts + edx * 4]          ; CL
    mov eax, [V_P]
    mov edx, eax
    shr edx, 2
    add eax, edx
    and eax, 7
    mov ebp, [0x00010000 + flgs + eax * 4]          ; the flags before
    mov ebx, [V_H]
    mov dword [V_C], 0

%assign NC 0
%macro ONE 2+
    mov byte [V_T], 0
    mov [V_M], esi
    mov eax, esi
    mov edx, edi
    push ebp
    popfd
    %2
%if NC & 1
    j%1 near %%t
%else
    j%1 short %%t
%endif
    adc ebx, eax
    jmp short %%e
%%t:
    lea ebx, [ebx + eax * 2 + 0x55]
    mov byte [V_T], 1
%%e:
    add ebx, [V_M]
    mov [V_M], esi
    mov eax, esi
    push ebp
    popfd
    %2
    nop
    nop
    set%1 byte [V_R]
    mov al, [V_R]
    cmp al, [V_T]
    je short %%ok
    mov dword [V_C], NC
    jmp near fail
%%ok:
%assign NC NC + 1
%endmacro
%macro CC 1+
    ONE o, %1
    ONE no, %1
    ONE b, %1
    ONE ae, %1
    ONE e, %1
    ONE ne, %1
    ONE be, %1
    ONE a, %1
    ONE s, %1
    ONE ns, %1
    ONE p, %1
    ONE np, %1
    ONE l, %1
    ONE ge, %1
    ONE le, %1
    ONE g, %1
%endmacro
%macro OPS 1
    CC %1 eax, 1
    CC %1 eax, 5
    CC %1 eax, cl
    CC %1 ax, 1
    CC %1 ax, 9
    CC %1 ax, cl
    CC %1 al, 1
    CC %1 ah, 3
    CC %1 al, cl
%endmacro
    OPS shl
    OPS shr
    OPS sar
    OPS rol
    OPS ror
    OPS rcl
    OPS rcr
    CC shld eax, edx, 3
    CC shrd eax, edx, cl
    CC shld ax, dx, cl
    CC shrd ax, dx, 7
    CC shr dword [V_M], 1
    CC sar word [V_M], cl
    CC shl byte [V_M], 4
    CC rcl dword [V_M], 1
    CC ror word [V_M], 2
    CC shr eax, 31
    CC sar eax, 31
    CC shl eax, 31

    add dword [V_N], NC
    mov [V_H], ebx
    mov eax, ebx
    out DATA_PORT, eax
    inc dword [V_P]
    cmp dword [V_P], 22
    jb near pass
    mov eax, [V_N]
    out DATA_PORT, eax
    mov al, 1
    out STATUS_PORT, al
    jmp $
fail:
    mov eax, 0xFA11FA11
    out DATA_PORT, eax
    mov eax, [V_C]
    out DATA_PORT, eax
    mov eax, [V_P]
    out DATA_PORT, eax
    movzx eax, byte [V_T]
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    jmp $
align 4
vals: dd 0x80000000, 0x00000001, 0xFFFFFFFF, 0x00000000, 0x12345678, 0x80008080, 0x7FFFFFFF, 0x00010101
      dd 0xC0000003, 0x40000000, 0x00008000, 0x00000080, 0xA5A5A5A5, 0x5A5A5A5A, 0x0000FF00, 0xFEDCBA98
cnts: dd 1, 0, 2, 31, 7, 8, 32, 15, 16, 33, 24
flgs: dd 0x00000002, 0x000008D7, 0x00000003, 0x00000042, 0x00000882, 0x00000006, 0x00000893, 0x00000046
