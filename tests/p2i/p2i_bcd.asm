; p2i_bcd.asm (P2i Lab, 2026-12-17): DAA, DAS, AAA and AAS. The FPGA builds' arithmetic unit takes their adjust decisions from
; the register that the microcode word reads, beside the operand selection (alu_alt.sv, alufast).
; 1. Each of them on all 256 values of AL, the four values of CF and AF and two of AH: AX and the defined flags against a
;    model built with other instructions.
; 2. Right behind the ADD, SUB, ADC or SBB that gives the value and the flags, four hundred pairs of operands each; the same
;    operation read back by PUSHFD first, then the model.
; 3. Sums and differences of eight packed digits (ADD, DAA, ADC, DAA ...), against the binary result turned to digits by DIV.
; Port E4: each part's number of checks, then a sum over all the results. After a failure: the part, AX and the flags before, the
; word found, the one expected. Status port E0: 01 pass, FF fail.
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
VAR     equ 0x00030000
V_N     equ VAR + 0x04
V_PART  equ VAR + 0x08
V_AX    equ VAR + 0x0C
V_FL    equ VAR + 0x10
V_SUM   equ VAR + 0x14
V_OP    equ VAR + 0x18
V_RND   equ VAR + 0x1C
V_A     equ VAR + 0x20
V_B     equ VAR + 0x24

start:
    mov esp, 0x0002F000
    cld
    mov edi, VAR
    mov ecx, 0x40
    xor eax, eax
    rep stosd
    mov dword [V_RND], 0x1234567

; ---- part 1 ----
    mov dword [V_PART], 1
%macro PART1 1                          ; operation number (0 DAA, 1 DAS, 2 AAA, 3 AAS)
    mov dword [V_OP], %1
    xor esi, esi                        ; AL, the flags (bits 9:8), AH's number (bits 12:10)
%%next:
    mov eax, esi
    mov edx, esi
    shr edx, 10
    mov ah, [cs:ahs + edx]
    mov edx, esi
    shr edx, 8
    and edx, 3
    movzx edx, byte [cs:fls + edx]
    mov [V_AX], eax
    mov [V_FL], edx
    push edx
    popfd
%if %1 = 0
    daa
%elif %1 = 1
    das
%elif %1 = 2
    aaa
%else
    aas
%endif
    pushfd
    pop ebx
    call check
    inc esi
    cmp esi, 2 * 1024
    jb %%next
%endmacro
    PART1 0
    PART1 1
    PART1 2
    PART1 3
    call report

; ---- part 2 ----
    mov dword [V_PART], 2
%macro PART2 3                          ; the operation before, the adjust, its number
    mov dword [V_OP], %3
    mov edi, 400
%%next:
    call random
    mov [V_A], eax
    mov edx, eax
    shr edx, 8                          ; the operands: AL and DL; AH; the carry before: bit 16
    and eax, 0x0000F0FF
    bt dword [V_A], 16
    %1 al, dl
    pushfd
    pop ecx
    movzx eax, ax
    mov [V_AX], eax
    and ecx, 0x11
    mov [V_FL], ecx
    mov eax, [V_A]
    and eax, 0x0000F0FF
    bt dword [V_A], 16
    %1 al, dl
    %2
    pushfd
    pop ebx
    call check
    dec edi
    jnz %%next
%endmacro
    PART2 add, daa, 0
    PART2 adc, daa, 0
    PART2 sub, das, 1
    PART2 sbb, das, 1
    PART2 add, aaa, 2
    PART2 sub, aas, 3
    call report

; ---- part 3 ----
    mov dword [V_PART], 3
    mov edi, 100
p3:
    call random
    xor edx, edx
    mov ecx, 100000000
    div ecx
    mov [V_A], edx
    call random
    xor edx, edx
    mov ecx, 100000000
    div ecx
    mov [V_B], edx
    mov eax, [V_A]
    call digits
    mov esi, eax                        ; the first number's digits
    mov eax, [V_B]
    call digits
    mov ebx, eax                        ; the second's
    ; the sum, two digits at a time
    mov [V_AX], esi
    mov [V_FL], ebx
    mov al, [V_AX]
    add al, [V_FL]
    daa
    mov [V_AX], al
%assign k 1
%rep 3
    mov al, [V_AX + k]
    adc al, [V_FL + k]
    daa
    mov [V_AX + k], al
%assign k k + 1
%endrep
    mov ecx, [V_AX]
    mov eax, [V_A]
    add eax, [V_B]
    xor edx, edx
    push ecx
    mov ecx, 100000000
    div ecx
    pop ecx
    mov eax, edx
    call digits
    cmp eax, ecx
    jne near fail3
    call account
    ; the difference
    mov [V_AX], esi
    mov [V_FL], ebx
    mov al, [V_AX]
    sub al, [V_FL]
    das
    mov [V_AX], al
%assign k 1
%rep 3
    mov al, [V_AX + k]
    sbb al, [V_FL + k]
    das
    mov [V_AX + k], al
%assign k k + 1
%endrep
    mov ecx, [V_AX]
    mov eax, [V_A]
    sub eax, [V_B]
    jnc short .pos
    add eax, 100000000
.pos:
    call digits
    cmp eax, ecx
    jne near fail3
    call account
    dec edi
    jnz near p3
    call report
    mov eax, [V_SUM]
    out DATA_PORT, eax
    mov al, 1
    out STATUS_PORT, al
    hlt

; EAX = 0 to 99999999 -> its eight digits, packed. Uses EDX.
digits:
    push ecx
    push ebx
    push esi
    xor ebx, ebx
    mov esi, 8
.l: xor edx, edx
    mov ecx, 10
    div ecx
    or ebx, edx
    ror ebx, 4
    dec esi
    jnz .l
    mov eax, ebx
    pop esi
    pop ebx
    pop ecx
    ret

random:                                 ; EAX = the next pseudo-random number
    mov eax, [V_RND]
    imul eax, eax, 1103515245
    add eax, 12345
    mov [V_RND], eax
    ror eax, 11
    ret

report:
    mov eax, [V_N]
    out DATA_PORT, eax
    mov dword [V_N], 0
    ret

; EAX: the result (AX), EBX: its flags; [V_AX], [V_FL]: AX and CF, AF before, [V_OP] the operation. Keeps ESI, EDI.
check:
    movzx eax, ax
    mov ebp, eax
    mov eax, [V_AX]
    movzx eax, ax
    mov edx, [V_FL]
    xor ecx, ecx                        ; the low adjust
    push eax
    and al, 0x0F
    cmp al, 9
    pop eax
    seta cl
    test dl, 0x10
    setnz ch
    or cl, ch
    and ecx, 1
    cmp dword [V_OP], 2
    jae near .ascii
    cmp al, 0x99                        ; the high one
    seta ch
    and dl, 1
    or ch, dl
    and ch, 1
    movzx edx, cl
    neg edx
    and edx, 6
    push ecx
    movzx ecx, ch
    neg ecx
    and ecx, 0x60
    add edx, ecx
    pop ecx
    cmp dword [V_OP], 0
    jne short .das
    add al, dl
    jmp short .flags
.das:                                   ; (a borrow out of the low adjust alone sets CF too)
    test cl, cl
    jz short .nob
    cmp al, 6
    jae short .nob
    mov ch, 1
.nob:
    sub al, dl
.flags:                                 ; SF, ZF and PF of AL, AF = the low adjust, CF = the high one
    or al, al
    push eax
    pushfd
    pop edx
    pop eax
    and edx, 0xC4
    test cl, cl
    jz short .noaf
    or edx, 0x10
.noaf:
    test ch, ch
    jz short .nocf
    or edx, 1
.nocf:
    and ebx, 0xD5
    jmp short .cmp
.ascii:
    mov edx, 0
    test cl, cl
    jz short .none
    mov edx, 0x11
    cmp dword [V_OP], 2
    jne short .aas
    add eax, 0x106
    jmp short .none
.aas:
    sub eax, 0x106
.none:
    and eax, 0xFF0F
    and ebx, 0x11
.cmp:
    shl edx, 16
    mov dx, ax                          ; expected: the flags above AX
    shl ebx, 16
    mov bx, bp
    cmp ebx, edx
    jne short fail
    mov eax, ebx
account:
    mov ecx, [V_SUM]
    rol ecx, 5
    add ecx, eax
    mov [V_SUM], ecx
    inc dword [V_N]
    ret
fail:
    mov eax, [V_PART]
    out DATA_PORT, eax
    mov eax, [V_OP]
    out DATA_PORT, eax
    mov eax, [V_AX]
    out DATA_PORT, eax
    mov eax, [V_FL]
    out DATA_PORT, eax
    mov eax, ebx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    jmp short failed
fail3:
    mov edx, eax
    mov eax, 3
    out DATA_PORT, eax
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
failed:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

ahs: db 0x00, 0xFF
fls: db 0x00, 0x01, 0x10, 0x11
