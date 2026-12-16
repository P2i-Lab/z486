; p2i_fint.asm (P2i Lab): the x87's 16-bit and 64-bit integer operands: FILD m16, FIADD ... FIDIVR m16 and FILD m64.
;
; Both cores take them on the direct paths of the x87 (x87_unit.sv direct_m16: the microcode B50 to B55; FILD m64 as FLD m64)
; when every exception is masked, else in the 80386 routines 4E0 and 4DB. Each sequence below is run twice from the same FPU
; state: with the m16 form, and with the same operation's m32 form on the same address, where the memory holds the word
; sign-extended; for FILD m64, the other form is FLD m80 of the same number. The registers, the FNSAVE image (but the
; instruction pointer and the opcode; for FILD m64 the operand pointer too), what the handlers of #DB, #NM, #GP and #MF counted
; and saw, and the memory must be the same. 20 sequences x 10 forms x 3 control words, the four values in turn. Then the pointers of
; FNSTENV behind each kind of form, and an operand that ends on the segment's last byte (no #GP).
; Port E4: the number of checks, then a checksum of every record of the m32 and m80 forms; after a failure: control word *
; 10000h + form * 100h + sequence (77h, 78h, 79h in bits 31-24: the parts behind), the item, the value found, the expected one. Status port E0: 01 pass, FF fail.

BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODEB       equ 0x00010000              ; this program's base
MEM         equ 0x00030100              ; the operand's place
RECG        equ 0x00034000              ; what the m32 and m80 forms gave
RECT        equ 0x00034200              ; what the others gave
PAGE2       equ 0x00033000              ; a page's start
GLIM        equ 0x000301FF              ; GS's limit
NSEQ        equ 20
NFORM       equ 10                      ; the last one is FILD m64
NCW         equ 3
NVAL        equ 4
NREC        equ 19                      ; a record: 8 dwords of memory, EAX, EDX, 9 of the handlers; then FNSAVE's 27

start:
    mov esp, 0x0004F000
    cld
    lgdt [CODEB + gdtr]
    lidt [CODEB + idtr]
    mov eax, cr0
    or eax, 0x20                        ; CR0.NE
    mov cr0, eax
    sti
    xor ebx, ebx                        ; BL the sequence, BH the form, bits 23-16 the control word
next:
    movzx eax, bl
    movzx edx, bh
    imul edx, edx, NSEQ
    add edx, eax
    mov ecx, [CODEB + told + edx * 4]
    mov ebp, [CODEB + tnew + edx * 4]
    mov edi, RECG
    call run
    mov ecx, ebp
    mov edi, RECT
    call run
    xor ecx, ecx
.cmp:
    cmp ecx, NREC + 3                   ; FNSAVE: the instruction pointer, then its selector and the opcode
    je .skip
    cmp ecx, NREC + 4
    je .skip
    cmp bh, NFORM - 1                   ; FILD m64: the operand pointer too
    jne .do
    cmp ecx, NREC + 5
    je .skip
.do:
    inc dword [CODEB + checks]
    mov eax, [RECG + ecx * 4]
    rol dword [CODEB + sum], 1
    add [CODEB + sum], eax
    mov eax, [RECT + ecx * 4]
    cmp eax, [RECG + ecx * 4]
    jne bad
.skip:
    inc ecx
    cmp ecx, NREC + 27
    jb .cmp
    inc bl
    cmp bl, NSEQ
    jb next
    xor bl, bl
    inc bh
    cmp bh, NFORM
    jb next
    xor bh, bh
    add ebx, 0x10000
    mov eax, ebx
    shr eax, 16
    cmp al, NCW
    jb next

; the pointers that FNSTENV stores behind each kind of form
%macro PTR 2+                           ; the opcode's 11 bits, the instruction (its operand at EDI)
    inc ebx
    fninit
    fld1
    fldz
%%i:
    %2
    fnstenv [RECT]
    mov ecx, 3                          ; the instruction's address
    mov edx, %%i
    mov eax, [RECT + 12]
    cmp eax, edx
    jne bad2
    inc ecx                             ; its selector and opcode
    mov edx, (%1 << 16) + 8
    mov eax, [RECT + 16]
    and eax, 0x07FFFFFF
    cmp eax, edx
    jne bad2
    inc ecx                             ; the operand's address
    mov edx, edi
    mov eax, [RECT + 20]
    cmp eax, edx
    jne bad2
    inc ecx                             ; and selector
    mov edx, 0x10
    movzx eax, word [RECT + 24]
    cmp eax, edx
    jne bad2
    add dword [CODEB + checks], 4
%endmacro
    mov ebx, 0x77000000
    mov edi, MEM + 2
    mov dword [edi], 3
    mov dword [edi + 4], 0
    PTR 0x707, fild word [edi]
    PTR 0x607, fiadd word [edi]
    PTR 0x60F, fimul word [edi]
    PTR 0x617, ficom word [edi]
    PTR 0x637, fidiv word [edi]
    mov edi, MEM + 8
    mov dword [edi], 5
    mov dword [edi + 4], 0
    PTR 0x72F, fild qword [edi]
    PTR 0x307, fild dword [edi]
; FILD m64 of numbers with more than 32 bits, at an aligned place and across two lines
    mov ebx, 0x79000000
    fninit
.big:
    movzx ecx, bl
    imul ecx, ecx, 18
    mov eax, [CODEB + bigs + ecx]
    mov edx, [CODEB + bigs + ecx + 4]
    mov [MEM + 8], eax
    mov [MEM + 12], edx
    mov [MEM + 0x5B], eax
    mov [MEM + 0x5F], edx
    fild qword [MEM + 8]
    fstp tword [RECT]
    fild qword [MEM + 0x5B]
    fstp tword [RECT + 16]
%assign k 0
%rep 5
    mov dx, [CODEB + bigs + ecx + 8 + 2 * k]
    mov ax, [RECT + 2 * k]
    cmp ax, dx
    jne bad2
    mov ax, [RECT + 16 + 2 * k]
    cmp ax, dx
    jne bad2
%assign k k + 1
%endrep
    add dword [CODEB + checks], 10
    inc ebx
    cmp bl, NBIG
    jb .big
; an operand that ends on the segment's last byte, and one that begins behind it
    mov ebx, 0x78000000
    mov ecx, 1
    mov eax, 0x18
    mov gs, ax
    mov word [GLIM - 1], 7
    mov dword [CODEB + cnt + 8], 0
    fninit
    fild word [gs:GLIM - 1]
    fistp dword [MEM]
    xor edx, edx
    mov eax, [CODEB + cnt + 8]
    cmp eax, edx
    jne bad2
    inc ecx
    mov edx, 7
    mov eax, [MEM]
    cmp eax, edx
    jne bad2
    inc ecx
    mov word [GLIM], 9
    fild word [gs:GLIM]                 ; its second byte is beyond the limit: #GP, then the load
    fistp dword [MEM]
    mov edx, 1
    movzx eax, byte [CODEB + cnt + 8]
    cmp eax, edx
    jne bad2
    inc ecx
    mov edx, 9
    mov eax, [MEM]
    cmp eax, edx
    jne bad2
    add dword [CODEB + checks], 4

    mov eax, [CODEB + checks]
    out DATA_PORT, eax
    mov eax, [CODEB + sum]
    out DATA_PORT, eax
    mov al, 0x01
    out STATUS_PORT, al
    hlt

bad:
    mov eax, ebx
    out DATA_PORT, eax
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, [RECT + ecx * 4]
    out DATA_PORT, eax
    mov eax, [RECG + ecx * 4]
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
bad2:                                   ; EAX the value found, EDX the expected one
    xchg eax, ebx
    out DATA_PORT, eax
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, ebx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

; the value at EDI (as a 64-bit integer, then 16 bytes on as an m80 number)
put:
    push esi
    push ecx
    push edi
    mov ecx, 8
    rep movsd
    pop edi
    pop ecx
    pop esi
    ret

; the sequence at ECX from a known state; its record at EDI
run:
    pushad
    mov ebp, edi
    push ecx
    mov edi, CODEB + cnt
    xor eax, eax
    mov ecx, 9
    rep stosd
    movzx esi, bl                       ; the value: one of the four
    movzx eax, bh
    add esi, eax
    mov eax, ebx
    shr eax, 16
    add esi, eax
    and esi, NVAL - 1
    shl esi, 5
    add esi, CODEB + vals
    mov edi, MEM                        ; aligned
    call put
    mov edi, MEM + 0x41                 ; at an odd address
    call put
    mov edi, MEM + 0x83                 ; in two double words
    call put
    mov edi, MEM + 0xCF                 ; in two lines
    call put
    mov edi, PAGE2 - 1                  ; in two pages
    call put
    mov edi, GLIM + 1                   ; beyond the limit
    call put
    mov eax, 0x18
    mov gs, ax
    fninit
    mov eax, ebx
    shr eax, 16
    movzx eax, al
    fldcw [CODEB + cws + eax * 2]
    fld tword [CODEB + v3]
    fld tword [CODEB + v2]
    fld tword [CODEB + v1]
    fld tword [CODEB + v0]
    mov edi, MEM
    mov eax, 0x11111111
    mov edx, 0x22222222
    pop ecx
    call ecx
    mov edi, ebp
    mov [edi + 32], eax
    mov [edi + 36], edx
    mov esi, MEM
    mov ecx, 8
    rep movsd
    add edi, 8
    mov esi, CODEB + cnt
    mov ecx, 9
    rep movsd
    fnsave [edi]
    popad
    ret

%macro SEQS 4                           ; the instruction, its operand's size, its place behind the integer's, the name's end
s0_%4:
    %1 %2 [edi + %3]
    fnstsw ax
    ret
s1_%4:                                  ; its place just written
    mov ecx, [edi + %3]
    mov dword [edi + %3], 0x00110011
    mov [edi + %3], ecx
    %1 %2 [edi + %3]
    ret
s2_%4:                                  ; behind a calculation
    fmul st0, st1
    %1 %2 [edi + %3]
    fxch st1
    ret
s3_%4:                                  ; two, then a third from another place
    %1 %2 [edi + %3]
    %1 %2 [edi + %3]
    %1 %2 [edi + 0x41 + %3]
    ret
s4_%4:                                  ; between two changes of the control word
    fnstcw [edi + 0x38]
    mov ax, [edi + 0x38]
    xor ah, 0x0C
    mov [edi + 0x3A], ax
    fldcw [edi + 0x3A]
    %1 %2 [edi + %3]
    fldcw [edi + 0x38]
    %1 %2 [edi + %3]
    fldcw [edi + 0x3A]
    ret
s5_%4:                                  ; CR0.TS: #NM, then the instruction
    int 0x33
    %1 %2 [edi + %3]
    ret
s6_%4:                                  ; a division by zero: pending if it is unmasked
    fldz
    fdivp st1, st0
    %1 %2 [edi + %3]
    fwait
    ret
s7_%4:                                  ; beyond the limit: #GP, then the instruction
    %1 %2 [gs:GLIM + 1 + %3]
    fnstsw ax
    ret
s8_%4:                                  ; single stepping
    pushfd
    or dword [esp], 0x100
    popfd
    %1 %2 [edi + %3]
    mov eax, [edi]
    %1 %2 [edi + %3]
    %1 %2 [edi + 0x41 + %3]
    pushfd
    and dword [esp], ~0x100
    popfd
    ret
s9_%4:                                  ; a branch's target, then a branch
    cmp edi, esi
    jne .a
    hlt
.a: %1 %2 [edi + %3]
    jmp short .b
    hlt
.b: fnstsw ax
    ret
s10_%4:                                 ; on the stack
    sub esp, 16
    mov eax, [edi + %3]
    mov [esp], eax
    mov eax, [edi + 4 + %3]
    mov [esp + 4], eax
    mov eax, [edi + 8 + %3]
    mov [esp + 8], eax
    xor eax, eax
    %1 %2 [esp]
    add esp, 16
    ret
s11_%4:                                 ; misaligned
    %1 %2 [edi + 0x41 + %3]
    ret
s12_%4:
    %1 %2 [edi + 0x83 + %3]
    fld1
    ret
s13_%4:
    %1 %2 [edi + 0xCF + %3]
    fabs
    ret
s14_%4:                                 ; in two pages that are not in the TLB
    mov eax, cr3
    mov cr3, eax
    %1 %2 [PAGE2 - 1 + %3]
    fnstsw ax
    ret
s15_%4:                                 ; an empty register, or a full stack
    ffree st0
    %1 %2 [edi + %3]
    fld1
    fld1
    fld1
    fld1
    %1 %2 [edi + %3]
    fwait
    fnstsw ax
    ret
s16_%4:                                 ; the end of the 64 KB of 16-bit addressing
    push edi
    push esi
    mov esi, edi
    mov edi, 0xFFE0 - %3
    call put
    mov edi, 0xFFE0
    %1 %2 [word di]
    pop esi
    pop edi
    ret
s17_%4:                                 ; a store of the integer side over its place, behind it
    mov ecx, [edi + %3]
    %1 %2 [edi + %3]
    mov dword [edi + %3], 0x00220022
    fnstsw ax
    mov [edi + %3], ecx
    %1 %2 [edi + %3]
    ret
s18_%4:                                 ; CR0.TS, beyond the limit: #NM, #GP, then the instruction
    int 0x33
    %1 %2 [gs:GLIM + 1 + %3]
    ret
s19_%4:                                 ; its result stored at once
    %1 %2 [edi + %3]
    fst dword [edi + 0x38]
    mov eax, [edi + 0x38]
    %1 %2 [edi + %3]
    fstp qword [edi + 0x38]
    mov edx, [edi + 0x3C]
    mov dword [edi + 0x38], 0
    mov dword [edi + 0x3C], 0
    ret
%endmacro
%macro NAMES 1
    dd s0_%1, s1_%1, s2_%1, s3_%1, s4_%1, s5_%1, s6_%1, s7_%1, s8_%1, s9_%1
    dd s10_%1, s11_%1, s12_%1, s13_%1, s14_%1, s15_%1, s16_%1, s17_%1, s18_%1, s19_%1
%endmacro
    SEQS fild, dword, 0, o0
    SEQS fiadd, dword, 0, o1
    SEQS fimul, dword, 0, o2
    SEQS ficom, dword, 0, o3
    SEQS ficomp, dword, 0, o4
    SEQS fisub, dword, 0, o5
    SEQS fisubr, dword, 0, o6
    SEQS fidiv, dword, 0, o7
    SEQS fidivr, dword, 0, o8
    SEQS fld, tword, 16, o9
    SEQS fild, word, 0, n0
    SEQS fiadd, word, 0, n1
    SEQS fimul, word, 0, n2
    SEQS ficom, word, 0, n3
    SEQS ficomp, word, 0, n4
    SEQS fisub, word, 0, n5
    SEQS fisubr, word, 0, n6
    SEQS fidiv, word, 0, n7
    SEQS fidivr, word, 0, n8
    SEQS fild, qword, 0, n9

; what a handler sees goes to cnt: how many times, then the status word
vdb:
    push eax
    inc dword [CODEB + cnt]
    xor eax, eax
    mov dr6, eax
    pop eax
    iretd
vnm:                                    ; (and how many #GP came before it)
    push eax
    movzx eax, byte [CODEB + cnt + 8]
    shl eax, 16
    inc eax
    add [CODEB + cnt + 4], eax
    clts
    pop eax
    iretd
vgp:
    push eax
    inc dword [CODEB + cnt + 8]
    mov eax, 0x10
    mov gs, ax
    pop eax
    add esp, 4
    iretd
vmf:
    push eax
    inc dword [CODEB + cnt + 12]
    xor eax, eax
    fnstsw ax
    rol dword [CODEB + cnt + 20], 5
    add [CODEB + cnt + 20], eax
    fnclex
    pop eax
    iretd
vts:
    push eax
    mov eax, cr0
    or al, 8
    mov cr0, eax
    pop eax
    iretd
virq:
    iretd

align 4
told:
    NAMES o0
    NAMES o1
    NAMES o2
    NAMES o3
    NAMES o4
    NAMES o5
    NAMES o6
    NAMES o7
    NAMES o8
    NAMES o9
tnew:
    NAMES n0
    NAMES n1
    NAMES n2
    NAMES n3
    NAMES n4
    NAMES n5
    NAMES n6
    NAMES n7
    NAMES n8
    NAMES n9
v0      dt 1234.5
v1      dt 3.25
v2      dt -77.0
v3      dt 0.1
align 4
%macro VAL 2                            ; a word's value: as a 64-bit integer, then as an m80 number, 32 bytes in all
    dq %1
    dq 0x0BAD0BAD0BAD0BAD
    dt %2
    times 6 db 0
%endmacro
vals:
    VAL 12345, 12345.0
    VAL 0, 0.0
    VAL -32768, -32768.0
    VAL -3, -3.0
NBIG        equ 8
%macro BIG 2
    dq %1
    dt %2
%endmacro
bigs:
    BIG 0x7FFFFFFFFFFFFFFF, 9223372036854775807.0
    BIG 0x8000000000000000, -9223372036854775808.0
    BIG 0x0000000100000000, 4294967296.0
    BIG 0xFFFFFFFEFFFFFFFF, -4294967297.0
    BIG 0x1234567890ABCDEF, 1311768467294899695.0
    BIG 0x00000000FFFFFFFF, 4294967295.0
    BIG 0xFFFFFFFF00000000, -4294967296.0
    BIG 0x0000000080000000, 2147483648.0
cws     dw 0x037F, 0x0C7F, 0x1332
align 4
checks  dd 0
sum     dd 0
cnt     times 9 dd 0
idtr    dw 0x34 * 8 - 1
        dd CODEB + idt
gdtr    dw 4 * 8 - 1
        dd CODEB + gdt
align 8
gdt     dq 0
        dw 0xFFFF, 0x0000, 0x9B01, 0x00CF
        dw 0xFFFF, 0x0000, 0x9300, 0x00CF
        dw GLIM & 0xFFFF, 0x0000, 0x9300, 0x0040 + (GLIM >> 16)
idt     dq 0
        dw vdb, 0x0008, 0x8E00, 0x0000
        times 5 dq 0
        dw vnm, 0x0008, 0x8E00, 0x0000
        times 5 dq 0
        dw vgp, 0x0008, 0x8E00, 0x0000
        times 2 dq 0
        dw vmf, 0x0008, 0x8E00, 0x0000
        times 15 dq 0
        dw virq, 0x0008, 0x8E00, 0x0000
        times 18 dq 0
        dw vts, 0x0008, 0x8E00, 0x0000
