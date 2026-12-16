; p2i_x87tf.asm (P2i Lab): single stepping through the x87 forms that run from overlays.
;
; With TF set, #DB comes after every instruction, once, with the EIP of the next one. The last word of
; a direct x87 load executes twice when the load waited for its operand: the microcode ROM, which
; moves during that wait, holds the same word for the delay slot. Its second RNI ended the instruction
; again one cycle after the trap was taken, and the core stopped for ever. Each form below is stepped
; with its operand in the L1 (just read) and not in the L1 (a line of its own), with a few integer
; forms for comparison.
; Port E4: the number of steps; after a failure: the form * 16 + the variant, the steps found, the
; expected, the sum of the EIPs found, the expected. Status port E0: 01 pass, FF fail.

BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODEB       equ 0x00010000              ; this program's base
WARM        equ 0x00030100              ; the operand's place, read just before
COLD        equ 0x00040000              ; operands never read: 40h further each time
NSTEP       equ 7
%define OFS(x) (x - start)

start:
    cld
    lgdt [CODEB + gdtr]
    lidt [CODEB + idtr]
    mov eax, cr0
    or eax, 0x20                        ; CR0.NE
    mov cr0, eax
    xor ebx, ebx                        ; the form
next:
    mov byte [CODEB + variant], 0       ; 1: an operand that is not in the L1
var:
    movzx ecx, byte [CODEB + variant]
    mov esp, 0x0004F000
    mov edi, WARM
    jecxz .warm
    mov edi, [CODEB + cold]
    add dword [CODEB + cold], 0x40
    jmp short .place
.warm:
    mov eax, [edi]
    mov eax, [edi + 4]
    mov eax, [edi + 8]
.place:
    fninit
    fld tword [CODEB + three]
    fld tword [CODEB + three]
    fld1
    xor eax, eax
    mov [CODEB + steps], eax
    mov [CODEB + sum], eax
    mov esi, [CODEB + forms + ebx * 4]
    pushfd
    or dword [esp], 0x100
    popfd                               ; stepped from here: JMP, the form, MOV, JMP, PUSHFD, AND, POPFD
    jmp esi
back:
    pushfd
.a: and dword [esp], ~0x100
.b: popfd
.c: mov esp, 0x0004F000
    mov esi, [CODEB + forms + ebx * 4]
    movzx ebp, byte [CODEB + lens + ebx]
    lea edx, [esi + esi * 2]            ; the form, its successor, the jump behind it, then the four here
    lea edx, [edx + ebp * 2 + 2 + OFS(back) + OFS(back.a) + OFS(back.b) + OFS(back.c)]
    mov eax, [CODEB + steps]
    cmp eax, NSTEP
    jne bad
    add [CODEB + total], eax
    cmp edx, [CODEB + sum]
    jne bad
    inc byte [CODEB + variant]
    cmp byte [CODEB + variant], 2
    jb var
    inc ebx
    cmp ebx, NFORM
    jb next
    mov eax, [CODEB + total]
    out DATA_PORT, eax
    mov al, 0x01
    out STATUS_PORT, al
    hlt
bad:
    mov eax, ebx
    shl eax, 4
    or al, [CODEB + variant]
    out DATA_PORT, eax
    mov eax, [CODEB + steps]
    out DATA_PORT, eax
    mov eax, NSTEP
    out DATA_PORT, eax
    mov eax, [CODEB + sum]
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

vdb:                                    ; counts the steps and adds their EIPs
    push eax
    inc dword [CODEB + steps]
    mov eax, [esp + 4]
    add [CODEB + sum], eax
    pop eax
    iretd

%assign nf 0
%macro FORM 1+
f%[nf]:
    %1
f%[nf]e:
    mov eax, eax
    jmp back
%assign nf nf + 1
%endmacro
    FORM fld dword [edi]
    FORM fadd dword [edi]
    FORM fmul dword [edi]
    FORM fcom dword [edi]
    FORM fcomp dword [edi]
    FORM fsub dword [edi]
    FORM fdivr dword [edi]
    FORM fild dword [edi]
    FORM fiadd dword [edi]
    FORM fild word [edi]
    FORM fld qword [edi]
    FORM fadd qword [edi]
    FORM fmul qword [edi]
    FORM fcomp qword [edi]
    FORM fild qword [edi]
    FORM fld tword [edi]
    FORM fst dword [edi]
    FORM fstp dword [edi]
    FORM fist dword [edi]
    FORM fistp dword [edi]
    FORM fistp word [edi]
    FORM fst qword [edi]
    FORM fstp qword [edi]
    FORM fistp qword [edi]
    FORM fstp tword [edi]
    FORM fnstsw ax
    FORM fnstsw word [edi]
    FORM fnstcw word [edi]
    FORM fldcw word [CODEB + cw]
    FORM fxch st1
    FORM fadd st0, st1
    FORM fmulp st1, st0
    FORM fld st1
    FORM fstp st1
    FORM fcom st1
    FORM fchs
    FORM fwait
    FORM o16 fld dword [edi]
    FORM o16 fstp dword [edi]
    FORM fld dword [edi + 1]
    FORM fstp dword [edi + 3]
    FORM mov eax, [edi]
    FORM add eax, [edi]
    FORM mov [edi], eax
    FORM add [edi], eax
    FORM push dword [edi]
    FORM pop dword [edi]
    FORM rep movsd
    FORM imul eax, [edi]
    FORM bt [edi], eax
NFORM       equ nf

align 4
forms:
%assign k 0
%rep nf
    dd f%[k]
%assign k k + 1
%endrep
lens:
%assign k 0
%rep nf
    db f%[k]e - f%[k]
%assign k k + 1
%endrep
align 4
three   dt 3.0
cw      dw 0x037F
align 4
cold    dd COLD
steps   dd 0
sum     dd 0
total   dd 0
variant dd 0
idtr    dw 2 * 8 - 1
        dd CODEB + idt
gdtr    dw 3 * 8 - 1
        dd CODEB + gdt
align 8
gdt     dq 0
        dw 0xFFFF, 0x0000, 0x9B01, 0x00CF
        dw 0xFFFF, 0x0000, 0x9300, 0x00CF
idt     dq 0
        dw vdb, 0x0008, 0x8E00, 0x0000
