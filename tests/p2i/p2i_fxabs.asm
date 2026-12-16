; p2i_fxabs.asm (P2i Lab): FXCH right behind an arithmetic instruction (fpu_core, xabs: the exchange done while the
; arithmetic instruction runs). Every case runs twice from the same FPU state: the arithmetic instruction and the FXCH
; back to back, then with an FWAIT between them (the FXCH alone, once the result is written). The FPU images (FNSAVE) must
; be the same: the registers, the tags, TOP, C1 and the flags, the last opcode.
;   13 arithmetic forms (ST(0) or ST(i) as destination, with and without pop, m32, m64 and integer operands), FXCH
;   ST(1) to ST(7) (some of these registers are empty: the stack fault), 4 instructions behind (none, one that uses the
;   new ST(0), a store with pop, a second FXCH and an addition), under 3 control words (0x037F with 5 values on the
;   stack, 0x007F, single precision, with 8, 0x133A, three exceptions unmasked, with 8).
; Port E4: the sum of all the images; port E0: 1, or 0 with the number of the first bad case on port E4.
BITS 32
ORG 0
D           equ 0x00020000              ; operands
A1          equ 0x00021000              ; image, back to back
A2          equ 0x00021100              ; image, with FWAIT
%define CASE_N  ebp

%macro ONE 4+                           ; FWAIT or not, image, FXCH number, the arithmetic form
    call setup
    %4
%if %1
    fwait
%endif
    fxch st%3
%endmacro

%macro BEHIND 1                         ; the instruction behind the FXCH
%if %1 = 1
    fadd st0, st1
%elif %1 = 2
    fstp dword [D + 0x100]
%elif %1 = 3
    fxch st2
    fadd st0, st1
%endif
%endmacro

%macro PAIR 3+                          ; FXCH number, behind, the arithmetic form
%if %1 = 7                              ; (with IM unmasked, not the register that a pop empties)
    cmp dword [conf], 2
    je near %%over
%endif
    mov edi, A1
    ONE 0, A1, %1, %3
    BEHIND %2
    fnsave [edi]
    mov edi, A2
    ONE 1, A2, %1, %3
    BEHIND %2
    fnsave [edi]
    call compare
%%over:
%endmacro

%assign f 0
%macro FORM 1+                          ; every FXCH number for one form, each with one of the four instructions behind
%assign i 1                             ; (p2i_fxabsf: with the four of them)
%rep 7
%ifdef FULL
%assign b 0
%rep 4
    PAIR i, b, %1
%assign b b + 1
%endrep
%else
%assign b (i + f) % 4
    PAIR i, b, %1
%endif
%assign i i + 1
%endrep
%assign f f + 1
%endmacro

start:
    mov esp, 0x0003F000
    mov esi, D
    mov dword [esi], 0x3FAAAAAB         ; m32: 1.3333334
    mov dword [esi + 4], 0x55555555     ; m64: 1.3333333333333333 (low, high)
    mov dword [esi + 8], 0x3FF55555
    mov dword [esi + 12], 7             ; m32 integer
    xor eax, eax
    mov [sum], eax
    xor CASE_N, CASE_N
    mov dword [conf], 4
next_conf:
    mov eax, [conf]
    mov ecx, eax
    and ecx, 3
    movzx ecx, word [cs:cws + ecx * 2]
    mov [cwv], cx
    shr eax, 2
    mov [depth], eax
    jmp near forms
compare:                                ; the two images, the instruction and operand pointers left out
    inc CASE_N
    push esi
    xor ecx, ecx
    mov edx, [sum]
.l:
    mov eax, [A1 + ecx]
    cmp ecx, 12
    je .skip
    cmp ecx, 20
    je .skip
    cmp eax, [A2 + ecx]
    jne near bad
    add edx, eax
    rol edx, 3
.skip:
    add ecx, 4
    cmp ecx, 108
    jb .l
    mov [sum], edx
    pop esi
    ret
bad:
    mov eax, CASE_N
    out 0xE4, eax
    mov eax, ecx
    out 0xE4, eax
    mov eax, [A1 + ecx]
    out 0xE4, eax
    mov eax, [A2 + ecx]
    out 0xE4, eax
    mov al, 0
    out 0xE0, al
    hlt
setup:                                  ; the FPU state of every case
    fninit
    fldcw [cwv]
    cmp dword [depth], 0
    jne .five
    fld tword [cs:v7]
    fld tword [cs:v6]
    fld tword [cs:v5]
.five:
    fld tword [cs:v4]
    fld tword [cs:v3]
    fld tword [cs:v2]
    fld tword [cs:v1]
    fld tword [cs:v0]
    ret
align 4
cws: dw 0x037F, 0x007F, 0x133A, 0x037F
align 16
v0: dt 1.1
v1: dt -2.7182818284590452354
v2: dt 3.1415926535897932385
v3: dt 0.3333333333333333333333
v4: dt 1234.56789
v5: dt -0.000123456789
v6: dt 7.7
v7: dt 9.87654321e5
cwv     equ 0x00021200
depth   equ 0x00021204
conf    equ 0x00021208
sum     equ 0x0002120C
align 16
forms:
    FORM fadd st0, st2
    FORM fadd st2, st0
    FORM faddp st1, st0
    FORM faddp st3, st0
    FORM fmul st0, st1
    FORM fmulp st2, st0
    FORM fsub st0, st3
    FORM fsubrp st1, st0
    FORM fdiv st0, st1
    FORM fadd dword [esi]
    FORM fmul dword [esi]
    FORM fsub qword [esi + 4]
    FORM fiadd dword [esi + 12]
    ; the configurations: conf bits 1:0 the control word, bit 2 the depth (0x133A with 5 values is left out: an FXCH of
    ; an empty register raises an unmasked exception there): 4, 1, 2
    mov eax, [conf]
    cmp eax, 2
    je .end
    mov ecx, 1
    cmp eax, 4
    je .set
    mov ecx, 2
.set:
    mov [conf], ecx
    jmp near next_conf
.end:
    mov eax, [sum]
    out 0xE4, eax
    mov eax, CASE_N
    out 0xE4, eax
    mov al, 1
    out 0xE0, al
    hlt
