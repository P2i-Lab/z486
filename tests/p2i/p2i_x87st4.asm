; p2i_x87st4.asm (P2i Lab): FST, FSTP, FIST and FISTP m32 in 32-bit code against the same stores behind 66h.
;
; The Fast core runs an x87 m32 store with a 32-bit operand size from a short overlay (microcode B34
; to B36); behind 66h it runs the overlay of before (9D3). Every sequence below is assembled with
; each prefix and run from the same FPU state: the memory around the operand, the registers, the
; FNSAVE image (but the instruction pointer and opcode), and what the handlers of #DB, #NM, #GP and
; #MF counted and saw must be the same. 19 sequences x 4 stores x 4 control words: a store behind
; each kind of x87 instruction, its place read at once by the integer side and by the x87, an address
; just computed, CR0.TS, an error pending, a store that raises an exception itself, an empty
; register, a segment limit, CR0.TS with that limit (#NM first), single stepping, branches, the stack, a misaligned operand.
; Interrupts may be fuzzed (vector 20h, an IRET). p2i_fstpf.asm has the page faults.
; Port E4: the number of checks; after a failure: control word * 65536 + store * 256 + sequence, the
; item, the value found, the expected. Status port E0: 01 pass, FF fail.

BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODEB       equ 0x00010000              ; this program's base
MEM         equ 0x00030100              ; the operand's place
RECG        equ 0x00034000              ; what the stores behind 66h gave
RECT        equ 0x00034200              ; what the others gave
GLIM        equ 0x0003010F              ; GS's limit: 2 bytes into an operand at MEM + 0Eh
NSEQ        equ 19
NST         equ 4
NCW         equ 4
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
    xor ebx, ebx                        ; BL the sequence, BH the store, bits 16 on the control word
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
    inc dword [CODEB + checks]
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
    cmp bh, NST
    jb next
    xor bh, bh
    add ebx, 0x10000
    cmp ebx, NCW * 0x10000
    jb next
    mov eax, [CODEB + checks]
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

; the sequence at ECX from a known state; its record at EDI
run:
    pushad
    mov ebp, edi
    push ecx
    mov edi, MEM - 8
    mov eax, 0xEEEEEEEE
    mov ecx, 8
    rep stosd
    mov edi, CODEB + cnt
    xor eax, eax
    mov ecx, 9
    rep stosd
    mov eax, 0x18
    mov gs, ax
    fninit
    mov eax, ebx
    shr eax, 16
    fldcw [CODEB + cws + eax * 2]
    fld tword [CODEB + v3]
    fld tword [CODEB + v2]
    fld tword [CODEB + v1]
    fld tword [CODEB + v0]
    mov edi, MEM
    mov esi, CODEB + src
    mov eax, 0x11111111
    mov edx, 0x22222222
    pop ecx
    call ecx
    mov edi, ebp
    mov [edi + 32], eax
    mov [edi + 36], edx
    mov esi, MEM - 8
    mov ecx, 8
    rep movsd
    add edi, 8
    mov esi, CODEB + cnt
    mov ecx, 9
    rep movsd
    fnsave [edi]
    popad
    ret

%macro SEQS 3                           ; the prefix, the store, the name's end
s0_%3:                                  ; its place read at once
    %1 %2 dword [edi]
    mov eax, [edi]
    ret
s1_%3:                                  ; the result of the addition just before it
    fadd st0, st1
    %1 %2 dword [edi]
    fld dword [edi]
    ret
s2_%3:
    fxch st2
    %1 %2 dword [edi]
    mov al, [edi + 1]
    mov edx, [edi]
    ret
s3_%3:
    fld dword [esi]
    %1 %2 dword [edi]
    %1 %2 dword [edi + 4]
    ret
s4_%3:
    fmul dword [esi]
    %1 %2 dword [edi]
    xchg eax, [edi]
    ret
s5_%3:                                  ; a store of the integer side over it
    fild dword [esi + 4]
    %1 %2 dword [edi]
    mov [edi], edx
    mov eax, [edi]
    ret
s6_%3:
    fdiv st0, st1
    %1 %2 dword [edi]
    fnstsw ax
    ret
s7_%3:                                  ; an address just computed
    lea edx, [edi + 8]
    %1 %2 dword [edx]
    %1 %2 dword [edi]
    ret
s8_%3:                                  ; CR0.TS: #NM, then the store
    int 0x33
    %1 %2 dword [edi]
    mov eax, [edi]
    ret
s9_%3:                                  ; a division by zero: pending if it is unmasked
    fldz
    fdivp st1, st0
    %1 %2 dword [edi]
    fwait
    ret
s10_%3:                                 ; too large: the store's own exception
    fld tword [CODEB + big]
    %1 %2 dword [edi]
    fwait
    %1 %2 dword [edi + 4]
    ret
s11_%3:                                 ; an empty register
    ffree st0
    %1 %2 dword [edi]
    fwait
    mov eax, [edi]
    ret
s12_%3:                                 ; beyond the limit: #GP, then the store
    %1 %2 dword [gs:MEM + 0x0E]
    mov eax, [edi + 0x0E]
    ret
s13_%3:                                 ; single stepping
    pushfd
    or dword [esp], 0x100
    popfd
    %1 %2 dword [edi]
    mov eax, [edi]
    %1 %2 dword [edi + 4]
    fld1
    %1 %2 dword [edi + 8]
    pushfd
    and dword [esp], ~0x100
    popfd
    ret
s14_%3:                                 ; a branch's target, then a branch
    cmp edi, esi
    jne .a
    hlt
.a: %1 %2 dword [edi]
    jmp short .b
    hlt
.b: mov eax, [edi]
    ret
s15_%3:                                 ; on the stack
    push eax
    %1 %2 dword [esp]
    pop edx
    ret
s16_%3:                                 ; misaligned
    %1 %2 dword [edi + 1]
    fld dword [edi + 1]
    %1 %2 dword [edi + 6]
    ret
s17_%3:                                 ; its place used by the next calculation
    %1 %2 dword [edi]
    fsub dword [edi]
    %1 %2 dword [edi]
    fcom dword [edi]
    fnstsw ax
    ret
s18_%3:                                 ; CR0.TS, beyond the limit: #NM, #GP, then the store
    int 0x33
    %1 %2 dword [gs:MEM + 0x0E]
    mov eax, [edi + 0x0E]
    ret
%endmacro
%macro NAMES 1
    dd s0_%1, s1_%1, s2_%1, s3_%1, s4_%1, s5_%1, s6_%1, s7_%1, s8_%1
    dd s9_%1, s10_%1, s11_%1, s12_%1, s13_%1, s14_%1, s15_%1, s16_%1, s17_%1, s18_%1
%endmacro
    SEQS o16, fst, o0
    SEQS o16, fstp, o1
    SEQS o16, fist, o2
    SEQS o16, fistp, o3
    SEQS o32, fst, n0
    SEQS o32, fstp, n1
    SEQS o32, fist, n2
    SEQS o32, fistp, n3

; what a handler sees goes to cnt: how many times, then the operand's place and the status word
vdb:
    push eax
    inc dword [CODEB + cnt]
    mov eax, [MEM]
    rol dword [CODEB + cnt + 16], 3
    add [CODEB + cnt + 16], eax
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
    mov eax, [MEM]
    rol dword [CODEB + cnt + 24], 3
    add [CODEB + cnt + 24], eax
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
tnew:
    NAMES n0
    NAMES n1
    NAMES n2
    NAMES n3
v0      dt 1234.5
v1      dt 3.25
v2      dt -77.0
v3      dt 0.1
big     dt 1.0e300
align 4
src     dd 2.75, 12345
cws     dw 0x037F, 0x0C7F, 0x1332, 0x0340
checks  dd 0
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
