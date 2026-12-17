; p2i_ldcw.asm (P2i Lab): FLDCW m16, the x87's control word loaded from memory.
;
; Both cores take it on a direct path in three words (x87_unit.sv cw4: the microcode A20 to A22; the same words for the m16 integer
; forms) when no exception can stop it, else in the 80386 routine 4DF. Each sequence below is run twice from the same FPU state: with
; FLDCW, and with a longer way to the same end (FWAIT, FNSTENV, the word written into the image, FLDENV). The registers, the FNSAVE
; image (but the instruction pointer), what the handlers of #NM, #GP, #PF and #MF counted and saw, in their order, and the memory must be
; the same. 24 sequences x 4 pairs of control words (every exception masked, or those of C and Pascal run-time libraries). Then FLDCW
; single-stepped.
; Port E4: the number of checks, then a checksum of every record of the longer way; after a failure: the pair * 100h + sequence (78h in
; bits 31-24: single steps), the item, the value found, the expected one. Status port E0: 01 pass, FF fail.

BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODEB       equ 0x00010000              ; this program's base
MEM         equ 0x00030100              ; the operands' place: the pair's first word here, the second one at + 4
RECG        equ 0x00034000              ; what the longer way gave
RECT        equ 0x00034200              ; what FLDCW gave
ENVI        equ 0x00034400              ; the longer way's image
PAGE2       equ 0x00033000              ; a page's start
PAGE3       equ 0x00036000              ; a page that some sequences make absent
PTE3        equ 0x00001000 + (PAGE3 >> 12) * 4
GLIM        equ 0x000301FF              ; GS's limit
NSEQ        equ 24
NPAIR       equ 4
NREC        equ 18                      ; a record: 8 dwords of memory, EAX, EDX, 8 of the handlers; then FNSAVE's 27

start:
    mov esp, 0x0004F000
    cld
    lgdt [CODEB + gdtr]
    lidt [CODEB + idtr]
    mov eax, cr0
    or eax, 0x22                        ; CR0.NE and MP (FWAIT looks at TS too)
    mov cr0, eax
    xor ebx, ebx                        ; BL the sequence, BH the pair of control words
next:
    movzx edx, bl
    mov ecx, [CODEB + told + edx * 4]
    mov ebp, [CODEB + tnew + edx * 4]
    mov edi, RECG
    call run
    mov ecx, ebp
    mov edi, RECT
    call run
    xor ecx, ecx
.cmp:
    cmp ecx, NREC + 3                   ; FNSAVE: the instruction pointer
    je .skip
    inc dword [CODEB + checks]
    mov eax, [RECG + ecx * 4]
    rol dword [CODEB + sum], 1
    add [CODEB + sum], eax
    mov edx, eax
    mov eax, [RECT + ecx * 4]
    cmp eax, edx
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
    cmp bh, NPAIR
    jb next

; single steps: one #DB behind each instruction, the right words in the end
    mov ebx, 0x78000000
    mov ecx, 1
    fninit
    mov dword [MEM], 0x0C7F0F7F
    mov dword [CODEB + cnt], 0
    pushfd
    or dword [esp], 0x100
    popfd
    fldcw [MEM]                         ; (the first #DB comes behind this one)
    fldcw [MEM + 2]
    nop
    fldcw [MEM]
    fild word [MEM + 2]
    fldcw [MEM + 2]
    fnstcw [MEM + 4]
    pushfd
    and dword [esp], ~0x100
    popfd
    mov edx, 10
    mov eax, [CODEB + cnt]
    cmp eax, edx
    jne bad
    inc ecx
    mov edx, 0x0C7F
    movzx eax, word [MEM + 4]
    cmp eax, edx
    jne bad
    add dword [CODEB + checks], 2

    mov eax, [CODEB + checks]
    out DATA_PORT, eax
    mov eax, [CODEB + sum]
    out DATA_PORT, eax
    mov al, 0x01
    out STATUS_PORT, al
    hlt

bad:                                    ; EAX the value found, EDX the expected one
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

; the sequence at ECX from a known state; its record at EDI
run:
    pushad
    mov ebp, edi
    push ecx
    mov edi, CODEB + cnt
    xor eax, eax
    mov ecx, 8
    rep stosd
    mov edi, MEM
    mov ecx, 8
    mov eax, 0x55AA1234
    rep stosd
    movzx edx, bh
    mov eax, [CODEB + pairs + edx * 4]
    mov edx, eax
    shr edx, 16                         ; AX the first word, DX the second one
    mov [MEM], ax
    mov [MEM + 4], dx
    mov [MEM + 0x41], ax                ; at an odd address
    mov [MEM + 0x83], dx                ; in two double words
    mov [MEM + 0xCF], ax                ; in two lines
    mov [PAGE2 - 1], dx                 ; in two pages
    mov [GLIM], ax                      ; the second byte is beyond GS's limit
    mov [PAGE3 + 0x10], dx
    mov [PAGE3 - 1], ax
    mov word [MEM + 0x10], 3            ; an integer operand
    mov dword [MEM + 0x14], 0x40B00000  ; 5.5
    mov eax, 0x18
    mov gs, ax
    fninit
    fldcw [MEM]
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
    mov ecx, 8
    rep movsd
    fnsave [edi]
    popad
    ret

%macro LDNEW 1                          ; what is tested
    fldcw [%1]
%endmacro
%macro LDOLD 1                          ; the longer way to the same end
    fwait
    push eax
    fnstenv [ENVI]
    mov ax, [%1]
    mov [ENVI], ax
    fldenv [ENVI]
    pop eax
%endmacro

%macro SEQS 2                           ; the way, the name's end
s0_%2:
    %1 edi + 4
    fnstcw [edi + 0x18]
    ret
s1_%2:                                  ; a conversion as C's compilers make it
    fnstcw [edi + 0x18]
    mov ax, [edi + 0x18]
    or ah, 0x0C
    mov [edi + 0x1A], ax
    %1 edi + 0x1A
    fistp dword [edi + 0x1C]
    %1 edi + 0x18
    fistp dword [edi + 0x14]
    ret
s2_%2:                                  ; precision and rounding of the instructions behind it
    %1 edi + 4
    fdiv st0, st1
    %1 edi
    fdivp st2, st0
    ret
s3_%2:                                  ; a division in flight, then an addition
    fdiv st0, st2
    %1 edi + 4
    fadd st0, st1
    ret
s4_%2:                                  ; one behind the other
    %1 edi + 4
    %1 edi
    %1 edi + 4
    fnstcw [edi + 0x18]
    fdiv st0, st3
    %1 edi
    %1 edi + 4
    fmul st0, st1
    ret
s5_%2:                                  ; an exception that the next word may unmask
    fldz
    fdivr st0, st1
    mov word [edi + 0x18], 0x037B
    %1 edi + 0x18
    fld1
    fstp st0
    %1 edi
    ret
s6_%2:                                  ; its place just written
    mov ax, [edi + 4]
    mov [edi + 0x18], ax
    %1 edi + 0x18
    mov word [edi + 0x18], 0x0F7F
    fnstcw [edi + 0x1A]
    ret
s7_%2:                                  ; at an odd address, in two double words
    %1 edi + 0x41
    fadd st0, st2
    %1 edi + 0x83
    fadd st0, st2
    ret
s8_%2:                                  ; in two lines, in two pages
    %1 edi + 0xCF
    fnstcw [edi + 0x18]
    mov eax, cr3
    mov cr3, eax
    %1 PAGE2 - 1
    xor eax, eax
    fsub st0, st2
    ret
s9_%2:                                  ; beyond the limit: #GP, then the instruction
    %1 gs:GLIM
    fnstcw [edi + 0x18]
    ret
s10_%2:                                 ; an absent page: #PF, then the instruction
    call away
    %1 PAGE3 + 0x10
    fnstcw [edi + 0x18]
    fdiv st0, st1
    ret
s11_%2:                                 ; its second byte in an absent page
    call away
    %1 PAGE3 - 1
    fnstcw [edi + 0x18]
    ret
s12_%2:                                 ; CR0.TS: #NM comes before #GP
    call setts
    %1 gs:GLIM
    ret
s13_%2:                                 ; ...and before #PF
    call away
    call setts
    %1 PAGE3 + 0x10
    fst dword [edi + 0x1C]
    ret
s14_%2:                                 ; an exception that waits, if it is unmasked: #MF before #PF
    call away
    fldz
    fdivp st1, st0
    %1 PAGE3 + 0x10
    fwait
    ret
s15_%2:                                 ; #NM, #MF, #GP
    fldz
    fdivp st1, st0
    call setts
    %1 gs:GLIM
    fnstcw [edi + 0x18]
    ret
s16_%2:                                 ; a store before it, another behind it
    fst dword [edi + 0x18]
    %1 edi + 4
    fst dword [edi + 0x1C]
    mov dword [edi + 0x18], 0x00330033
    %1 edi
    ret
s17_%2:                                 ; between 16-bit integer operands
    fild word [edi + 0x10]
    %1 edi + 4
    fiadd word [edi + 0x10]
    %1 edi
    fidiv word [edi + 0x10]
    fistp word [edi + 0x18]
    ret
s18_%2:                                 ; the status, the environment behind it
    fdiv st0, st3
    %1 edi + 4
    fnstsw ax
    fstp st0
    %1 edi
    fnstsw [edi + 0x18]
    ret
s19_%2:                                 ; a branch's target, then branches
    mov ecx, 3
.a: jmp short .b
    hlt
.b: %1 edi + 4
    dec ecx
    jnz .a
    cmp ecx, edi
    jb .c
    hlt
.c: %1 edi
    jmp short .d
    hlt
.d: fnstcw [edi + 0x18]
    ret
s20_%2:                                 ; a fault in the instruction behind it
    %1 edi + 4
    mov dx, [gs:GLIM]
    fnstcw [edi + 0x18]
    call away
    %1 edi
    mov eax, [PAGE3 + 0x10]
    fadd st0, st1
    ret
s21_%2:                                 ; on the stack, with 16-bit addresses, scaled, its base just written
    push dword [edi + 4]
    %1 esp
    pop eax
    fadd st0, st2
    push edi
    mov ax, [edi]
    mov edi, 0xFFFE
    mov [edi], ax
    %1 word di
    pop edi
    fsub st0, st3
    mov esi, 1
    %1 edi + esi * 4
    mov ecx, edi
    %1 ecx
    ret
s22_%2:                                 ; FNINIT before it and behind it; an interrupt behind it
    fninit
    %1 edi + 4
    int 0x33
    fnstcw [edi + 0x18]
    %1 edi
    fninit
    fld1
    ret
s23_%2:                                 ; a single operand: a load of it, then one under the other word
    fld dword [edi + 0x14]
    %1 edi + 4
    fmul dword [edi + 0x14]
    fstp qword [edi + 0x18]
    %1 edi
    fld dword [edi + 0x14]
    fdivp st2, st0
    ret
%endmacro
%macro NAMES 1
    dd s0_%1, s1_%1, s2_%1, s3_%1, s4_%1, s5_%1, s6_%1, s7_%1, s8_%1, s9_%1, s10_%1, s11_%1
    dd s12_%1, s13_%1, s14_%1, s15_%1, s16_%1, s17_%1, s18_%1, s19_%1, s20_%1, s21_%1, s22_%1, s23_%1
%endmacro
    SEQS LDOLD, old
    SEQS LDNEW, new

away:                                   ; the third page: absent
    and dword [PTE3], ~1
    invlpg [PAGE3]
    ret
setts:
    push eax
    mov eax, cr0
    or al, 8
    mov cr0, eax
    pop eax
    ret

; what a handler sees goes to cnt: the order of the exceptions, then what each one saw
vdb:
    push eax
    inc dword [CODEB + cnt]
    xor eax, eax
    mov dr6, eax
    pop eax
    iretd
%macro ORDER 1
    shl dword [CODEB + cnt + 4], 4
    or byte [CODEB + cnt + 4], %1
%endmacro
vnm:
    ORDER 7
    clts
    iretd
vgp:
    push eax
    ORDER 0xD
    mov eax, [esp + 4]
    add [CODEB + cnt + 8], eax
    mov eax, 0x10
    mov gs, ax
    pop eax
    add esp, 4
    iretd
vpf:
    push eax
    ORDER 0xE
    mov eax, [esp + 4]
    add [CODEB + cnt + 12], eax
    mov eax, cr2                        ; (the page: the 80386 routine gives the operand's last byte, a 486 the first one)
    and eax, 0xFFFFF000
    rol dword [CODEB + cnt + 16], 5
    add [CODEB + cnt + 16], eax
    or dword [PTE3], 1
    invlpg [PAGE3]
    pop eax
    add esp, 4
    iretd
vmf:
    push eax
    ORDER 0xF
    xor eax, eax
    fnstsw ax
    rol dword [CODEB + cnt + 20], 5
    add [CODEB + cnt + 20], eax
    fnstcw [CODEB + cnt + 28]
    movzx eax, word [CODEB + cnt + 28]
    rol dword [CODEB + cnt + 24], 5
    add [CODEB + cnt + 24], eax
    fnclex
    pop eax
    iretd
vint:
    iretd

align 4
told:
    NAMES old
tnew:
    NAMES new
v0      dt 1234.5
v1      dt 3.25
v2      dt -77.0
v3      dt 0.1
align 4
pairs   dw 0x037F, 0x0C7F               ; every exception masked
        dw 0x1332, 0x1F32               ; invalid operation, zero divide and overflow unmasked (compilers of C and Pascal)
        dw 0x027F, 0x133A               ; masked, then not
        dw 0x0372, 0x047F               ; not, then masked
checks  dd 0
sum     dd 0
cnt     times 8 dd 0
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
        dw vpf, 0x0008, 0x8E00, 0x0000
        dq 0
        dw vmf, 0x0008, 0x8E00, 0x0000
        times 34 dq 0
        dw vint, 0x0008, 0x8E00, 0x0000
