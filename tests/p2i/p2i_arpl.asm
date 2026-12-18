; p2i_arpl.asm (P2i Lab, 2026-12-18): ARPL in front of an instruction that comes late.
;
; The microcode of ARPL ends at 6B4; two words later comes a "repeat" word (6B7) which waits until the low five bits of the
; microcode's counter are 0. The word two behind an instruction's end stays in the microcode ROM's output until the next instruction
; issues: with a count left by an older instruction it held the ROM for ever when the next instruction came late, its bytes still on
; their way from the memory, and the processor stood still.
; Each case runs in lines of its own, reached by a jump: an instruction that may leave a count (a segment register load, shifts by
; CL, MUL, IMUL, DIV, REP MOVSB, ENTER, BSF), then ARPL as the last bytes of a 16-byte line, with a register or a memory operand, then
; the next line's first instruction (NOP, SETZ, Jcc, PUSHF, a load). ZF and the operand must be right for the sixteen pairs of
; privilege levels. The whole runs twice: from a slow memory (mem_latency 30 in the .json), then from the caches.
; Port E4: the number of cases; or the case, the operand, ZF found, both expected. Port E0: 01 passed, F1 at the first difference.
BITS 16
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODEB       equ 0x00010000              ; this image
VAR         equ 0x00009000
CNT         equ VAR
RUN         equ VAR + 4
OPER        equ VAR + 0x40
BUF         equ VAR + 0x80

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    lgdt [gdtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:pm
BITS 32
pm: mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov esp, 0x8000
    mov dword [CNT], 0
    mov dword [RUN], 2
again:
%assign n 0
%macro COUNT 1                          ; what may leave a count
 %if %1 = 1
    mov gs, si
 %elif %1 = 2
    mov ds, si
 %elif %1 = 3
    shld edx, eax, cl
 %elif %1 = 4
    rcl edx, cl
 %elif %1 = 5
    mul ecx
 %elif %1 = 6
    div ecx
 %elif %1 = 7
    rep movsb
 %elif %1 = 8
    enter 4, 2
    leave
 %elif %1 = 9
    bsf edx, eax
 %elif %1 = 10
    sar byte [BUF], cl
 %elif %1 = 11
    imul edx, ecx
 %elif %1 = 12
    mov fs, si
 %endif
%endmacro
%macro NEXT 1                           ; what comes behind ARPL: in the end DL = ZF
 %if %1 = 0
    nop
    setz dl
 %elif %1 = 1
    setz dl
 %elif %1 = 2
    jz %%z
    mov dl, 0
    jmp short %%d
%%z:
    mov dl, 1
%%d:
 %elif %1 = 3
    pushfd
    pop edx
    shr edx, 6
    and edx, 1
 %else
    mov edi, [OPER]
    setz dl
 %endif
%endmacro
%macro ONE 3                            ; COUNT's number, 0 register / 1 memory, NEXT's number
 %assign d ((n * 0x2F35 + 0x1230) & 0xFFFC) | (n & 3)
 %assign s ((n * 0x5AD1 + 0x4320) & 0xFFFC) | ((n >> 2) & 3)
 %if (d & 3) < (s & 3)
  %assign e (d & 0xFFFC) | (s & 3)
  %assign z 1
 %else
  %assign e d
  %assign z 0
 %endif
    mov eax, 0x00345678 + n * 0x11
    mov ebx, 0x77770000 | s
 %if %2 = 0
    mov ebp, d
 %else
    mov ebp, OPER
    mov dword [ebp], 0x55550000 | d
 %endif
    mov ecx, 7
    xor edx, edx
    mov esi, 0x10
    mov edi, BUF
    jmp %%l
    align 64, nop
    times 64 nop
%%l:
    COUNT %1
 %if %2 = 0
    times 14 - ($ - %%l) nop
    arpl bp, bx
 %else
    times 13 - ($ - %%l) nop
    arpl [ebp], bx
 %endif
    NEXT %3
 %if %2 = 1
    mov ebp, [OPER]
    sub ebp, 0x55550000
 %endif
    mov ecx, n
    mov eax, e
    mov dh, z
    cmp ebp, eax
    jne near bad
    cmp dl, dh
    jne near bad
    inc dword [CNT]
 %assign n n + 1
%endmacro
%assign nx 0
%rep 5
 %assign c 0
 %rep 13
    ONE c, 0, nx
    ONE c, 1, nx
  %assign c c + 1
 %endrep
 %assign nx nx + 1
%endrep
%assign nx 0
%rep 5                                  ; once more with other privilege levels
 %assign c 0
 %assign n n + 3
 %rep 13
    ONE c, 1, nx
    ONE c, 0, nx
  %assign c c + 1
 %endrep
 %assign nx nx + 1
%endrep
    dec dword [RUN]
    jnz near again
    mov eax, [CNT]
    out DATA_PORT, eax
    cmp eax, 2 * 2 * 5 * 13 * 2
    mov al, 0x01
    je done
    mov al, 0xF1
done:
    out STATUS_PORT, al
    hlt
bad:
    movzx edi, dl
    movzx edx, dh
    xchg eax, ecx
    out DATA_PORT, eax                  ; the case
    mov eax, ebp
    out DATA_PORT, eax                  ; the operand found
    mov eax, edi
    out DATA_PORT, eax                  ; ZF found
    mov eax, ecx
    out DATA_PORT, eax                  ; both expected
    mov eax, edx
    out DATA_PORT, eax
    mov al, 0xF1
    out STATUS_PORT, al
    hlt
align 8
gdt:
    dq 0
    dw 0xFFFF, CODEB & 0xFFFF           ; 08: this image, 32 bits
    db CODEB >> 16, 0x9B, 0xCF, 0
    dw 0xFFFF, 0                        ; 10: everything
    db 0, 0x93, 0xCF, 0
gdtr:
    dw gdtr - gdt - 1
    dd CODEB + gdt
