; p2i_clocks.asm (P2i Lab): the clocks of common instructions, for the tables of CHANGES.md.
;
; Each case runs three times and the third run is timed: its code and data are in the caches, its branches are known.
; Port 80h: the number of the case, then the clocks of the timed run. `clocks_tab.py LOG...` makes a table of them: the
; clocks less those of the empty case 0, divided by the number in front of the colon in the case's comment.
; Port E4: 1; status port E0: 01. Nothing is compared: this program only measures.

BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CYCLE_PORT  equ 0xFC
TIME_PORT   equ 0x80
CODEB       equ 0x00010000
VARS        equ 0x00060000              ; the turn, the start, the result
D           equ 0x00050000              ; the operands
T           equ 0x00058000              ; addresses for CALL and JMP [m]

%macro BEGIN 1                          ; number of the case
    mov dword [VARS], 0
    jmp %%go
align 16
%%go:
%push c
%define %$num %1
%$again:
    mov esi, D
    mov edi, D + 0x2000
    mov ecx, 64
    mov ebx, 7
    mov edx, 3
    mov eax, 5
    cld
    in eax, CYCLE_PORT
    mov [VARS + 4], eax
    mov eax, 5
%endmacro
%macro FINISH 0
    in eax, CYCLE_PORT
    sub eax, [VARS + 4]
    mov [VARS + 8], eax
    inc dword [VARS]
    cmp dword [VARS], 3
    jb near %$again
    mov eax, %$num
    out TIME_PORT, eax
    mov eax, [VARS + 8]
    out TIME_PORT, eax
%pop
%endmacro
%macro R32 1+                           ; 32 times, with K = 0 to 31
%assign K 0
%rep 32
    %1
%assign K K + 1
%endrep
%endmacro

start:
    mov esp, 0x0004F000
    cld
    mov edi, D
    mov ecx, 0x1800
    mov eax, 0x00010003
.fill:
    stosd
    add eax, 0x00010001
    dec ecx
    jnz .fill
%assign K 0
%rep 32
    mov dword [T + K * 4], jt %+ K      ; for JMP [m]
%assign K K + 1
%endrep
    mov dword [T + 0x80], justret
    fninit
    fld1
    fstp tword [D + 0x3000]
    fld1
    fstp qword [D + 0x3010]

    BEGIN 0                             ; 0: nothing
    FINISH
    BEGIN 1                             ; 32: JMP to another line, behind a JMP
%assign K 0
%rep 32
    jmp short j1_ %+ K
align 16
j1_ %+ K:
%assign K K + 1
%endrep
    FINISH
    BEGIN 2                             ; 64: DEC and JNZ, one round
.l2:
    dec ecx
    jnz .l2
    FINISH
    BEGIN 3                             ; 64: LOOP to itself
.l3:
    loop .l3
    FINISH
    BEGIN 4                             ; 32: ADD [m],r in a row
    R32 add [esi + K * 4], ebx
    FINISH
    BEGIN 5                             ; 32: INC [m] in a row
    R32 inc dword [esi + K * 4]
    FINISH
    BEGIN 6                             ; 32: ADD [m],imm in a row
    R32 add dword [esi + K * 4], 5
    FINISH
    BEGIN 7                             ; 32: ADD [m],r of 8 bits in a row
    R32 add [esi + K], bl
    FINISH
    BEGIN 8                             ; 32: ADD [m],r of 16 bits in a row
    R32 add [esi + K * 2], bx
    FINISH
    BEGIN 9                             ; 32: ADD [m],r and LEA
%assign K 0
%rep 32
    add [esi + K * 4], ebx
    lea eax, [edx + 4]
%assign K K + 1
%endrep
    FINISH
    BEGIN 10                            ; 32: PUSH [m]
    R32 push dword [esi + K * 4]
    FINISH
    mov esp, 0x0004F000
    BEGIN 11                            ; 32: CALL [m] and RET
    R32 call [T + 0x80]
    FINISH
    BEGIN 12                            ; 32: CALL and RET
    R32 call justret
    FINISH
    BEGIN 13                            ; 32: JMP [m]
%assign K 0
%rep 32
    jmp [T + K * 4]
align 16
j2_ %+ K:
%assign K K + 1
%endrep
    FINISH
    BEGIN 14                            ; 32: IMUL r,[m], each waits for the one before
    R32 imul ebx, [esi + K * 4]
    FINISH
    BEGIN 15                            ; 32: MUL [m]
    R32 mul dword [esi + K * 4]
    FINISH
    BEGIN 16                            ; 32: LODSD
    R32 lodsd
    FINISH
    BEGIN 17                            ; 32: LODSB
    R32 lodsb
    FINISH
    BEGIN 18                            ; 32: CMC
    R32 cmc
    FINISH
    BEGIN 19                            ; 32: CLC or STC
%rep 16
    clc
    stc
%endrep
    FINISH
    BEGIN 20                            ; 32: MOVZX r16,m8
    R32 movzx ax, byte [esi + K]
    FINISH
    BEGIN 21                            ; 32: MOVZX r32,m8
    R32 movzx eax, byte [esi + K]
    FINISH
    BEGIN 22                            ; 32: ADD r16,r16 (prefix 66h)
    R32 add ax, bx
    FINISH
    BEGIN 23                            ; 32: MOVZX r32,r8 (prefix 0Fh)
    R32 movzx eax, bl
    FINISH
    BEGIN 24                            ; 256: REP STOSD, a double word
    mov ecx, 256
    rep stosd
    FINISH
    BEGIN 25                            ; 256: REP MOVSD, a double word
    mov ecx, 256
    rep movsd
    FINISH
    BEGIN 26                            ; 8: MOV, XOR and DIV r32
%rep 8
    mov eax, 0x7654321
    xor edx, edx
    div ebx
%endrep
    FINISH
    BEGIN 27                            ; 8: MOV, CDQ and IDIV r32
%rep 8
    mov eax, 0x7654321
    cdq
    idiv ebx
%endrep
    FINISH
    BEGIN 28                            ; 8: MOV, XOR and DIV r16
%rep 8
    mov eax, 0x4321
    xor edx, edx
    div bx
%endrep
    FINISH
    BEGIN 29                            ; 32: SHL r,1
    R32 shl eax, 1
    FINISH
    BEGIN 30                            ; 32: RCL r,1
    R32 rcl eax, 1
    FINISH
    BEGIN 31                            ; 16: FLD and FSTP of 80 bits
%assign K 0
%rep 16
    fld tword [esi + 0x3000]
    fstp tword [edi + K * 16]
%assign K K + 1
%endrep
    fwait
    FINISH
    BEGIN 32                            ; 16: FLD of 80 bits and FSTP ST(0)
%rep 16
    fld tword [esi + 0x3000]
    fstp st0
%endrep
    fwait
    FINISH
    BEGIN 33                            ; 16: FLD1 and FSTP of 80 bits
%assign K 0
%rep 16
    fld1
    fstp tword [edi + K * 16]
%assign K K + 1
%endrep
    fwait
    FINISH
    BEGIN 34                            ; 16: FLD and FSTP of 64 bits
%assign K 0
%rep 16
    fld qword [esi + 0x3010]
    fstp qword [edi + K * 16]
%assign K K + 1
%endrep
    fwait
    FINISH
    BEGIN 35                            ; 32: SHLD r,r,imm
    R32 shld eax, edx, 4
    FINISH
    BEGIN 36                            ; 32: CMP [m],r
    R32 cmp [esi + K * 4], ebx
    FINISH
    BEGIN 37                            ; 64: a loop that writes into its own code, one round
.l37:
    mov [CODEB + .l37 + 8], cl           ; the immediate of the OR behind it (6 bytes for this store)
    or edx, 0x12345678
    dec ecx
    jnz .l37
    FINISH

    BEGIN 38                            ; 32: LEA and JMP to another line
%assign K 0
%rep 32
    lea eax, [edx + 4]
    jmp short j3_ %+ K
align 16
j3_ %+ K:
%assign K K + 1
%endrep
    FINISH
    BEGIN 39                            ; 64: LEA and LOOP, one round
.l39:
    lea eax, [edx + 4]
    loop .l39
    FINISH
    BEGIN 40                            ; 32: INC [m] and LEA
%assign K 0
%rep 32
    inc dword [esi + K * 4]
    lea eax, [edx + 4]
%assign K K + 1
%endrep
    FINISH
    BEGIN 41                            ; 32: ADD [m],imm and LEA
%assign K 0
%rep 32
    add dword [esi + K * 4], 5
    lea eax, [edx + 4]
%assign K K + 1
%endrep
    FINISH
    BEGIN 42                            ; 32: OR [m],r of 8 bits and LEA
%assign K 0
%rep 32
    or [esi + K], bl
    lea eax, [edx + 4]
%assign K K + 1
%endrep
    FINISH
    BEGIN 43                            ; 32: LEA and ADD r16,r16 (prefix 66h)
%rep 32
    lea eax, [edx + 4]
    add di, bx
%endrep
    FINISH
    BEGIN 44                            ; 32: LEA and MOVZX r32,r8 (prefix 0Fh)
%rep 32
    lea eax, [edx + 4]
    movzx edi, bl
%endrep
    FINISH
    BEGIN 45                            ; 32: LODSD and LEA
%rep 32
    lodsd
    lea ebx, [edx + 4]
%endrep
    FINISH
    BEGIN 46                            ; 32: a conditional jump that is not taken
    xor eax, eax
%rep 32
    jnz near justret
%endrep
    FINISH
    BEGIN 47                            ; 32: MOV r,[m]
    R32 mov eax, [esi + K * 4]
    FINISH
    BEGIN 48                            ; 32: MOV [m],r
    R32 mov [edi + K * 4], eax
    FINISH
    BEGIN 49                            ; 64: ADD r,[m]; ADD r,4; DEC; JNZ, one round
.l49:
    add eax, [esi]
    add esi, 4
    dec ecx
    jnz .l49
    FINISH

    BEGIN 50                            ; 64: MOVZX r32,m8; ADD r16,r16; INC; DEC; JNZ, one round
.l50:
    movzx eax, byte [esi]
    add di, ax
    inc esi
    dec ecx
    jnz .l50
    FINISH
    BEGIN 51                            ; 64: MOV r16,[m]; SHR; MOVZX r32,r8; ADD; DEC; JNZ, one round
.l51:
    mov ax, [esi]
    shr eax, 3
    movzx ebx, al
    add edx, ebx
    dec ecx
    jnz near .l51
    FINISH

    mov eax, 1
    out DATA_PORT, eax
    mov al, 1
    out STATUS_PORT, al
    hlt
    jmp $
align 16
justret:
    ret
%assign K 0
%rep 32
jt %+ K equ j2_ %+ K
%assign K K + 1
%endrep
