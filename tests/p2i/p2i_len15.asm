; P2i Lab: an instruction of more than 15 bytes raises #GP(0) at its first byte, with nothing of it executed (Intel486 manual,
; interrupt 13; issue 21 of nand2mario/z486); one of 15 bytes runs. 32-bit protected mode, ring 0.
; A: one instruction of each kind, 15 bytes then 16: a store with an immediate, BTS (0F), FADD m32, PUSH m, JMP, CALL, REP MOVSB,
;    INC with the size prefixes, an invalid opcode (#UD at 15 bytes, #GP at 16).
; B: written code at the sixteen alignments: a load, then 0 to 45 prefix bytes before an ADD to memory of 6 bytes, 0 to 23 before an
;    XADD of 8 bytes (0F and SIB) and an ADD of 11 bytes (SIB, displacement, immediate): the prefetch queue holds 17 bytes for certain,
;    and a longer instruction must not wait for the others.
; C: the same instructions in a loop (a decoded copy may be kept there).
; Port E4: the number of #GP of A, B and C; BAD0ccxx after a failure (case cc, reason xx: 01 fault or not, 02 the result, 03 the
; fault's EIP, 04 its error code, 05 another fault). Status port E0: 01 pass, FF fail.

BITS 32
org 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
SEL_CODE0   equ 0x08
SEL_DATA0   equ 0x10
STACK_TOP   equ 0x3000
BUF         equ 0x4000
MEM         equ 0x5000
D           equ MEM - 0x1040            ; [ebp + eax*4 + D + n] = [MEM + n] with EBP = 1000h, EAX = 10h

%macro RUN 3+                           ; case, #GP wanted (0/1), the bytes
    mov dword [casen], %1 << 8
    mov dword [got], 0
    mov dword [feip], %%i
    mov dword [resume], %%n
%%i:  db %3
%%n:  cmp dword [got], %2
    jne near bad1
%endmacro
%macro WANT 2                           ; an operand, its value
    cmp %1, %2
    jne near bad2
%endmacro

start:
    cli
    lgdt [cs:gdt_desc]
    lidt [cs:idt_desc]
    mov ax, SEL_DATA0
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, STACK_TOP
    mov dword [total], 0
    mov dword [udgot], 0
    mov ebp, 0x1000
    mov eax, 0x10

    ; mov dword [ebp + eax*4 + D], 11111111h: 11 bytes
    mov dword [MEM], 0
    RUN 1, 0, 0x3E,0x3E,0x3E,0x3E, 0xC7,0x84,0x85, (D & 255),((D >> 8) & 255),0,0, 0x11,0x11,0x11,0x11
    WANT dword [MEM], 0x11111111
    RUN 2, 1, 0x3E,0x3E,0x3E,0x3E,0x3E, 0xC7,0x84,0x85, (D & 255),((D >> 8) & 255),0,0, 0x22,0x22,0x22,0x22
    WANT dword [MEM], 0x11111111
    ; bts dword [ebp + eax*4 + D + 4], 5: 9 bytes
    mov dword [MEM + 4], 0
    RUN 3, 0, 0x3E,0x3E,0x3E,0x3E,0x3E,0x3E, 0x0F,0xBA,0xAC,0x85, ((D + 4) & 255),((D >> 8) & 255),0,0, 5
    WANT dword [MEM + 4], 0x20
    RUN 4, 1, 0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E, 0x0F,0xBA,0xAC,0x85, ((D + 4) & 255),((D >> 8) & 255),0,0, 9
    WANT dword [MEM + 4], 0x20
    ; fadd dword [ebp + eax*4 + D + 8]: 7 bytes
    fninit
    fld1
    mov dword [MEM + 8], 0x40000000     ; 2.0
    RUN 5, 0, 0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E, 0xD8,0x84,0x85, ((D + 8) & 255),((D >> 8) & 255),0,0
    fst dword [MEM + 12]
    WANT dword [MEM + 12], 0x40400000   ; 3.0
    RUN 6, 1, 0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E, 0xD8,0x84,0x85, ((D + 8) & 255),((D >> 8) & 255),0,0
    fstp dword [MEM + 12]
    WANT dword [MEM + 12], 0x40400000
    fnstsw [MEM + 12]
    WANT word [MEM + 12], 0
    ; push dword [ebp + eax*4 + D + 8]: 7 bytes
    RUN 7, 0, 0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E, 0xFF,0xB4,0x85, ((D + 8) & 255),((D >> 8) & 255),0,0
    pop ebx
    WANT ebx, 0x40000000
    WANT esp, STACK_TOP
    RUN 8, 1, 0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E, 0xFF,0xB4,0x85, ((D + 8) & 255),((D >> 8) & 255),0,0
    WANT esp, STACK_TOP
    ; jmp rel32 over an INC EDX of one byte: 5 bytes
    xor edx, edx
    RUN 9, 0, 0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E, 0xE9,1,0,0,0, 0x42
    WANT edx, 0
    mov dword [casen], 10 << 8
    mov dword [got], 0
    mov dword [feip], .j16
    mov dword [resume], .j16n
.j16: db 0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E, 0xE9,1,0,0,0
.j16n: inc edx
    cmp dword [got], 1
    jne near bad1
    WANT edx, 1
    ; call rel32: 5 bytes
    RUN 11, 1, 0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E, 0xE8,0,0,0,0
    WANT esp, STACK_TOP
    ; rep movsb, 3 bytes
    mov dword [MEM + 16], 0x00CCBBAA
    mov dword [MEM + 20], 0
    mov esi, MEM + 16
    mov edi, MEM + 20
    mov ecx, 3
    cld
    RUN 12, 0, 0xF3,0x2E,0x2E,0x2E,0x2E,0x2E,0x2E,0x2E,0x2E,0x2E,0x2E,0x2E,0x2E,0x2E, 0xA4
    WANT dword [MEM + 20], 0x00CCBBAA
    WANT ecx, 0
    mov dword [MEM + 20], 0
    mov esi, MEM + 16
    mov edi, MEM + 20
    mov ecx, 3
    RUN 13, 1, 0xF3,0x2E,0x2E,0x2E,0x2E,0x2E,0x2E,0x2E,0x2E,0x2E,0x2E,0x2E,0x2E,0x2E,0x2E, 0xA4
    WANT dword [MEM + 20], 0
    WANT ecx, 3
    WANT esi, MEM + 16
    WANT edi, MEM + 20
    ; inc ax through seven pairs of size prefixes
    mov eax, 0x0001FFFF
    RUN 14, 0, 0x66,0x67,0x66,0x67,0x66,0x67,0x66,0x67,0x66,0x67,0x66,0x67,0x66,0x67, 0x40
    WANT eax, 0x00010000
    RUN 15, 1, 0x66,0x67,0x66,0x67,0x66,0x67,0x66,0x67,0x66,0x67,0x66,0x67,0x66,0x67,0x3E, 0x40
    WANT eax, 0x00010000
    ; 0F 0B: #UD at 15 bytes, #GP at 16
    RUN 16, 0, 0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E, 0x0F,0x0B
    WANT dword [udgot], 1
    RUN 17, 1, 0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E, 0x0F,0x0B
    WANT dword [udgot], 1
    mov eax, [total]
    out DATA_PORT, eax                  ; 9

    ; B
    mov dword [casen], 0x20 << 8
    mov dword [MEM], 1
    mov dword [MEM + 4], 0
    mov dword [ran], 0
    mov esi, tmpl_a
    call written
    mov dword [casen], 0x21 << 8
    mov esi, tmpl_x
    call written
    mov dword [casen], 0x22 << 8
    mov esi, tmpl_i
    call written
    mov eax, [total]
    out DATA_PORT, eax                  ; 9 + 16 * (36 + 16 + 19) = 1145

    ; C: add dword [ebp + eax*4 + D + 24], 1 (8 bytes) with 7 prefix bytes, then with 8, six times each
    mov dword [casen], 0x30 << 8
    mov ebp, 0x1000
    mov dword [MEM + 24], 0
    mov dword [got], 0
    mov dword [feip], .l16
    mov dword [resume], .l16n
    mov ecx, 6
.loop:
    mov eax, 0x10
    db 0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E, 0x83,0x84,0x85, ((D + 24) & 255),((D >> 8) & 255),0,0, 1
.l16: db 0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E,0x3E, 0x83,0x84,0x85, ((D + 24) & 255),((D >> 8) & 255),0,0, 1
.l16n: dec ecx
    jnz .loop
    cmp dword [got], 6
    jne near bad1
    WANT dword [MEM + 24], 6
    mov eax, [total]
    out DATA_PORT, eax                  ; 1151
    mov al, 1
    out STATUS_PORT, al
    hlt

; the instruction of [ESI]: its length, the prefix bytes to go to, its bytes; it adds 1 to [MEM + 4] with EAX = 1
written:
    xor ebx, ebx                        ; alignment
.align:
    xor edx, edx                        ; prefix bytes
.count:
    lea edi, [ebx + BUF]
    mov byte [edi], 0xA1                ; mov eax, [MEM]
    mov dword [edi + 1], MEM
    add edi, 5
    mov [feip], edi
    mov ecx, edx
    mov al, 0x3E
    rep stosb
    push esi
    mov ecx, [esi]
    add esi, 8
    rep movsb
    pop esi
    mov [resume], edi
    mov byte [edi], 0xC3
    mov dword [got], 0
    lea eax, [ebx + BUF]
    call eax
    mov eax, [esi]
    add eax, edx
    cmp eax, 15
    mov eax, 1
    ja .faults
    xor eax, eax
    inc dword [ran]
.faults:
    cmp [got], eax
    jne near bad1
    mov eax, [ran]
    cmp [MEM + 4], eax
    jne near bad2
    inc edx
    cmp edx, [esi + 4]
    jb .count
    inc ebx
    cmp ebx, 16
    jb .align
    ret
align 4
tmpl_a: dd 6, 46
    db 0x01,0x05                        ; add [MEM + 4], eax
    dd MEM + 4
align 4
tmpl_x: dd 8, 24
    db 0x0F,0xC1,0x04,0x85              ; xadd [eax*4 + MEM], eax
    dd MEM
align 4
tmpl_i: dd 11, 24
    db 0x81,0x04,0x85                   ; add dword [eax*4 + MEM], 1
    dd MEM
    dd 1

bad1: mov eax, 1
    jmp bad
bad2: mov eax, 2
    jmp bad
bad3: mov eax, 3
    jmp bad
bad4: mov eax, 4
    jmp bad
other: mov eax, 5
bad:
    or eax, [casen]
    or eax, 0xBAD00000
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

gp_handler:                             ; error code, EIP, CS, EFLAGS
    push eax
    cmp dword [esp + 4], 0
    jne bad4
    mov eax, [esp + 8]
    cmp eax, [feip]
    jne bad3
    cmp word [esp + 12], SEL_CODE0
    jne bad3
    inc dword [got]
    inc dword [total]
    mov eax, [resume]
    mov [esp + 8], eax
    pop eax
    add esp, 4
    iretd
ud_handler:                             ; EIP, CS, EFLAGS
    push eax
    mov eax, [esp + 4]
    cmp eax, [feip]
    jne bad3
    inc dword [udgot]
    mov eax, [resume]
    mov [esp + 4], eax
    pop eax
    iretd

align 8
casen: dd 0
got:   dd 0
udgot: dd 0
feip:  dd 0
resume:dd 0
total: dd 0
ran:   dd 0
align 8
gdt_start:
    dq 0
    dq 0x00CF9A010000FFFF               ; code, base 10000h
    dq 0x00CF92010000FFFF               ; data, base 10000h
gdt_end:
gdt_desc:
    dw gdt_end - gdt_start - 1
    dd 0x10000 + gdt_start
%macro GATE 1
    dw %1, SEL_CODE0
    db 0, 0x8E
    dw 0
%endmacro
align 8
idt_start:
%rep 6
    GATE other
%endrep
    GATE ud_handler
%rep 6
    GATE other
%endrep
    GATE gp_handler
%rep 4
    GATE other
%endrep
idt_end:
idt_desc:
    dw idt_end - idt_start - 1
    dd 0x10000 + idt_start
