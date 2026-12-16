; p2i_x87st8.asm (P2i Lab): FST, FSTP and FISTP m64 in 32-bit code against the same stores behind 66h.
;
; The Fast core runs an x87 m64 store with a 32-bit operand size from a short overlay (microcode B40
; to B43) whose one check stands for the eight bytes; behind 66h, and when those bytes are in two
; pages or not all inside the segment's limit, it runs the longer one (A00), as the 486 core always
; does. Every sequence below is assembled with each prefix and run from the same FPU state: the
; memory around the operand, the registers, the FNSAVE image (but the instruction pointer and
; opcode), and what the handlers of #DB, #NM, #GP and #MF counted and saw must be the same. 26
; sequences x 3 stores x 4 control words: those of p2i_x87st4.asm, and an operand whose high double
; word alone is beyond the limit, in two pages (aligned or not), at the end of a page, at the end of
; the 64 KB of 16-bit addressing, and in pages that the TLB has just lost. Interrupts may be fuzzed (vector 20h, an IRET).
; p2i_fstpf.asm has the page faults.
; Port E4: the number of checks, then a checksum of every record of the stores behind 66h; after a
; failure: control word * 65536 + store * 256 + sequence, the item, the value found, the expected.
; Status port E0: 01 pass, FF fail.

BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODEB       equ 0x00010000              ; this program's base
MEM         equ 0x00030100              ; the operand's place
RECG        equ 0x00034000              ; what the stores behind 66h gave
RECT        equ 0x00034200              ; what the others gave
GLIM        equ 0x0003010F              ; GS's limit: 2 bytes into an operand at MEM + 0Eh, 6 into one at MEM + 0Ah
PAGE2       equ 0x00033000              ; a page's start
NSEQ        equ 26
NST         equ 3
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
    cmp bh, NST
    jb next
    xor bh, bh
    add ebx, 0x10000
    cmp ebx, NCW * 0x10000
    jb next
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
    %1 %2 qword [edi]
    mov eax, [edi]
    mov edx, [edi + 4]
    ret
s1_%3:                                  ; the result of the addition just before it
    fadd st0, st1
    %1 %2 qword [edi]
    fld qword [edi]
    ret
s2_%3:
    fxch st2
    %1 %2 qword [edi]
    mov al, [edi + 5]
    mov edx, [edi + 4]
    ret
s3_%3:
    fld qword [esi + 8]
    %1 %2 qword [edi]
    %1 %2 qword [edi + 8]
    ret
s4_%3:
    fmul qword [esi + 8]
    %1 %2 qword [edi]
    xchg eax, [edi + 4]
    ret
s5_%3:                                  ; a store of the integer side over it
    fild dword [esi + 4]
    %1 %2 qword [edi]
    mov [edi + 4], edx
    mov eax, [edi]
    ret
s6_%3:
    fdiv st0, st1
    %1 %2 qword [edi]
    fnstsw ax
    ret
s7_%3:                                  ; an address just computed
    lea edx, [edi + 8]
    %1 %2 qword [edx]
    %1 %2 qword [edi]
    ret
s8_%3:                                  ; CR0.TS: #NM, then the store
    int 0x33
    %1 %2 qword [edi]
    mov eax, [edi]
    ret
s9_%3:                                  ; a division by zero: pending if it is unmasked
    fldz
    fdivp st1, st0
    %1 %2 qword [edi]
    fwait
    ret
s10_%3:                                 ; too large: the store's own exception
    fld tword [CODEB + big]
    %1 %2 qword [edi]
    fwait
    %1 %2 qword [edi + 8]
    ret
s11_%3:                                 ; an empty register
    ffree st0
    %1 %2 qword [edi]
    fwait
    mov eax, [edi]
    ret
s12_%3:                                 ; beyond the limit: #GP, then the store
    %1 %2 qword [gs:MEM + 0x0E]
    mov eax, [edi + 0x0E]
    ret
s13_%3:                                 ; single stepping
    pushfd
    or dword [esp], 0x100
    popfd
    %1 %2 qword [edi]
    mov eax, [edi + 4]
    %1 %2 qword [edi + 8]
    fld1
    %1 %2 qword [edi + 16]
    pushfd
    and dword [esp], ~0x100
    popfd
    ret
s14_%3:                                 ; a branch's target, then a branch
    cmp edi, esi
    jne .a
    hlt
.a: %1 %2 qword [edi]
    jmp short .b
    hlt
.b: mov eax, [edi]
    ret
s15_%3:                                 ; on the stack
    sub esp, 8
    %1 %2 qword [esp]
    pop edx
    pop eax
    ret
s16_%3:                                 ; misaligned
    %1 %2 qword [edi + 1]
    fld qword [edi + 1]
    %1 %2 qword [edi + 11]
    ret
s17_%3:                                 ; its place used by the next calculation
    %1 %2 qword [edi]
    fsub qword [edi]
    %1 %2 qword [edi]
    fcom qword [edi]
    fnstsw ax
    ret
s18_%3:                                 ; CR0.TS, beyond the limit: #NM, #GP, then the store
    int 0x33
    %1 %2 qword [gs:MEM + 0x0E]
    mov eax, [edi + 0x0E]
    ret
s19_%3:                                 ; the high double word alone beyond the limit: #GP, then the store
    %1 %2 qword [gs:MEM + 0x0A]
    mov eax, [edi + 0x0A]
    ret
s20_%3:                                 ; the last eight bytes of a page, then in two pages
    %1 %2 qword [PAGE2 - 8]
    %1 %2 qword [PAGE2 - 4]
    mov eax, [PAGE2 - 4]
    mov edx, [PAGE2]
    ret
s21_%3:                                 ; in two pages, misaligned, behind a calculation
    fadd st0, st1
    %1 %2 qword [PAGE2 - 7]
    mov eax, [PAGE2 - 7]
    mov edx, [PAGE2 - 3]
    ret
s22_%3:                                 ; the end of the 64 KB of 16-bit addressing
    push edi
    mov edi, 0xFFF4
    %1 %2 qword [word di]
    mov eax, [edi]
    mov edx, [edi + 4]
    pop edi
    ret
s23_%3:                                 ; one after the other, one of them in two pages
    %1 %2 qword [edi]
    %1 %2 qword [PAGE2 - 4]
    %1 %2 qword [edi + 8]
    mov eax, [PAGE2]
    ret
s24_%3:                                 ; in two pages that are not in the TLB: the check waits, the FPU does not
    mov eax, cr3
    mov cr3, eax
    %1 %2 qword [PAGE2 - 4]
    mov eax, [PAGE2 - 4]
    mov edx, [PAGE2]
    ret
s25_%3:                                 ; the same in one page
    mov eax, cr3
    mov cr3, eax
    %1 %2 qword [edi]
    mov eax, [edi]
    mov edx, [edi + 4]
    ret
%endmacro
%macro NAMES 1
    dd s0_%1, s1_%1, s2_%1, s3_%1, s4_%1, s5_%1, s6_%1, s7_%1, s8_%1
    dd s9_%1, s10_%1, s11_%1, s12_%1, s13_%1, s14_%1, s15_%1, s16_%1, s17_%1, s18_%1
    dd s19_%1, s20_%1, s21_%1, s22_%1, s23_%1, s24_%1, s25_%1
%endmacro
    SEQS o16, fst, o0
    SEQS o16, fstp, o1
    SEQS o16, fistp, o2
    SEQS o32, fst, n0
    SEQS o32, fstp, n1
    SEQS o32, fistp, n2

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
vgp:                                    ; (nothing of the operand may be written yet)
    push eax
    inc dword [CODEB + cnt + 8]
    mov eax, [MEM + 0x0A]
    rol dword [CODEB + cnt + 28], 3
    add [CODEB + cnt + 28], eax
    mov eax, [MEM + 0x0E]
    rol dword [CODEB + cnt + 28], 3
    add [CODEB + cnt + 28], eax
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
tnew:
    NAMES n0
    NAMES n1
    NAMES n2
v0      dt 1234.5
v1      dt 3.25
v2      dt -77.0
v3      dt 0.1
big     dt 1.0e3000
align 4
src     dd 2.75, 12345
        dq -1.1
cws     dw 0x037F, 0x0C7F, 0x1332, 0x0340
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
