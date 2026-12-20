; p2i_x87_dl.asm - P2i Lab (dl, the Fast core): x87 instructions with an m32 operand, each followed by each kind of instruction, with the
; operand: in the data cache; across two double words; across two lines; wholly past its segment's limit and across it (#GP: the
; handler loads a flat ES, the instruction restarts); in a page that is not present (#PF) and across two pages, the second one not
; present; in a line that the cache does not hold. Then the same behind a divide and one, two or three commands that fill the FPU's
; queue, then runs of such instructions, operands that are denormals, infinities and NaNs, a full and an empty FPU stack, and
; single steps.
; After each turn the whole x87 state (FNSAVE: the pointers too), EAX, the arithmetic flags, the memory written and what the fault's
; handler saw (its count, EIP, CR2 and the x87 environment at the fault) go into one word, sent to port E4: the words must be
; those of the core without the change (+p2i_dl_off, or the reference). Status E0: 01 at the end.
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODE_BASE   equ 0x00010000
DATA        equ 0x00020000
PT          equ 0x00001000
VALS        equ DATA                   ; 32 values
STO         equ DATA + 0x100           ; what the stores write
CWV         equ DATA + 0x140
RES         equ DATA + 0x200           ; the report
HENV        equ DATA + 0x300           ; the environment at the fault
FCNT        equ DATA + 0x340
FEIP        equ DATA + 0x344
FCR2        equ DATA + 0x348
COLDP       equ DATA + 0x34C
SEGB        equ DATA + 0x4000          ; the base of selectors 18h (limit 0FFFh) and 20h (flat)
DATA2       equ 0x00026000
DATA3       equ 0x0002A000
COLD        equ 0x00030000
COLD_END    equ 0x00036000
STACK0      equ 0x0003F000

align 8
gdt:
    dq 0
    dq 0x00cf9b010000ffff     ; 0x08: code, base 0x00010000
    dq 0x00cf93000000ffff     ; 0x10: data, base 0
    dq 0x0040930240000fff     ; 0x18: data, base SEGB, limit 0FFFh (bytes)
    dq 0x00cf93024000ffff     ; 0x20: data, base SEGB, flat
gdt_end:
gdt_desc:
    dw gdt_end - gdt - 1
    dd CODE_BASE + gdt

db_handler:                             ; single steps: the EIPs go into the report
    push eax
    mov eax, [esp + 4]
    rol dword [FEIP], 3
    xor [FEIP], eax
    inc dword [FCNT]
    pop eax
    iretd

gp_handler:
    push eax
    fnstenv [HENV]
    inc dword [FCNT]
    mov eax, [esp + 8]
    mov [FEIP], eax
    mov ax, 0x20
    mov es, ax
    pop eax
    add esp, 4
    iretd

pf_handler:
    push eax
    fnstenv [HENV]
    inc dword [FCNT]
    mov eax, [esp + 8]
    mov [FEIP], eax
    mov eax, cr2
    mov [FCR2], eax
    shr eax, 12
    or dword [PT + eax * 4], 1
    or dword [PT + eax * 4 + 4], 1
    pop eax
    add esp, 4
    iretd

mf_handler:                             ; an x87 exception that is not masked
    push eax
    fnstenv [HENV]
    fnclex
    fnstcw [STO + 14]
    or word [STO + 14], 0x003F
    fldcw [STO + 14]
    add dword [FCNT], 0x100
    mov eax, [esp + 4]
    rol dword [FEIP], 3
    xor [FEIP], eax
    pop eax
    iretd

align 8
idt:
    dq 0
    dw db_handler, 0x0008, 0x8e00, 0
    times 11 dq 0
    dw gp_handler, 0x0008, 0x8e00, 0
    dw pf_handler, 0x0008, 0x8e00, 0
    dq 0
    dw mf_handler, 0x0008, 0x8e00, 0
idt_end:
idt_desc:
    dw idt_end - idt - 1
    dd CODE_BASE + idt

align 4
ival:                                   ; VALS at the start
    dd 0x3F800000, 0x40490FDB, 0xC0200000, 0x3E99999A, 0x41200000, 0xBF19999A, 0x42C80000, 0x3DCCCCCD
    dd 0x40000000, 0x40400000, 0xC0800000, 0x3F000000, 0x41700000, 0x00000007, 0xFFFFFF9C, 0x00012345
    dd 0x00000001, 0x807FFFFF, 0x7F800000, 0xFF800000, 0x7FC01234, 0x7F800001, 0x00000000, 0x80000000
    dd 0x7F7FFFFF, 0x00800000, 0x5F000000, 0xDF000001, 0x4B800001, 0x33800000, 0x3F7FFFFF, 0xC2F00000
qv: dq 3.25
    dq -1234.0625
tv: dt 2.718281828459045
align 4
jt: dd 0, t1, t2, t3, t4, t5, t6, t7, t8

times 0x300 - ($ - $$) db 0x90
start:
    cli
    cld
    lgdt [cs:gdt_desc]
    lidt [cs:idt_desc]
    mov esp, STACK0
    mov eax, cr0
    or al, 0x20                         ; NE: an x87 exception is interrupt 16
    mov cr0, eax
    mov esi, CODE_BASE + ival
    mov edi, VALS
    mov ecx, 32
    rep movsd
    mov esi, 0                          ; values at each place that the operands come from
fill1:
    mov eax, esi
    imul eax, 0x01030507
    and eax, 0x00FFFFFF
    or eax, 0x3F000000
    mov [SEGB + 0x0FF0 + esi], eax
    mov [SEGB + 0x2000 + esi], eax
    xor eax, 0x80000000
    mov [DATA2 + esi], eax
    mov [DATA3 - 0x20 + esi], eax
    add esi, 4
    cmp esi, 0x40
    jb fill1
    mov edi, COLD
fill2:
    mov eax, edi
    imul eax, 0x00010503
    and eax, 0x00FFFFFF
    or eax, 0x3F000000
    mov [edi], eax
    add edi, 4
    cmp edi, COLD_END
    jb fill2
    mov dword [COLDP], COLD
    mov word [CWV], 0x027F              ; 53 bits, every exception masked
    jmp cases

;------------------------------------------------------------------------------ before each turn (ECX = its number)
setup:
    fninit
    fld dword [VALS + 0x20]
    fld dword [VALS + 0x24]
    fld dword [VALS + 0x28]
    fld dword [VALS + 0x2C]
    fld dword [VALS + 0x30]
    mov eax, 0x5A5A5A5A
    mov [STO], eax
    mov [STO + 4], eax
    mov [STO + 8], eax
    xor eax, eax
    mov [FCNT], eax
    mov [FEIP], eax
    mov [FCR2], eax
    mov [HENV], eax
    mov [HENV + 4], eax
    mov [HENV + 8], eax
    mov [HENV + 12], eax
    mov [HENV + 16], eax
    mov [HENV + 20], eax
    mov [HENV + 24], eax
    mov ax, 0x10
    mov es, ax
    mov edi, VALS + 4
    mov ebx, 0x13579BDF
    jmp [CODE_BASE + jt + ecx * 4]
t8: mov eax, [edi]                      ; in the cache
    ret
t7: mov edi, VALS + 6                   ; across two double words of one line
    mov eax, [edi]
    ret
t6: mov edi, VALS + 13                  ; across two lines
    mov eax, [edi]
    ret
t5: mov ax, 0x18                        ; wholly past the limit
    mov es, ax
    mov edi, 0x2004
    mov eax, [SEGB + 0x2004]
    ret
t4: mov ax, 0x18                        ; across the limit
    mov es, ax
    mov edi, 0x0FFE
    mov eax, [SEGB + 0x0FFE]
    ret
t3: mov eax, [DATA2 + 8]                ; in a page not present, its line in the cache
    and dword [PT + (DATA2 >> 12) * 4], 0xFFFFFFFE
    invlpg [DATA2]
    mov edi, DATA2 + 8
    ret
t2: and dword [PT + (DATA3 >> 12) * 4], 0xFFFFFFFE       ; across two pages, the second one not present
    invlpg [DATA3]
    mov edi, DATA3 - 2
    ret
t1: mov edi, [COLDP]                    ; in a line that the cache does not hold
    add dword [COLDP], 20
    ret

;------------------------------------------------------------------------------ after each turn
report:
    mov [RES + 108], eax
    pushfd
    pop eax
    and eax, 0x8C5
    mov [RES + 112], eax
    fnsave [RES]
    mov eax, [STO]
    mov [RES + 116], eax
    mov eax, [STO + 4]
    mov [RES + 120], eax
    mov eax, [STO + 8]
    mov [RES + 124], eax
    mov eax, [FCNT]
    mov [RES + 128], eax
    mov eax, [FEIP]
    mov [RES + 132], eax
    mov eax, [FCR2]
    mov [RES + 136], eax
    mov eax, [HENV]
    mov [RES + 140], eax
    mov eax, [HENV + 4]
    mov [RES + 144], eax
    mov eax, [HENV + 8]
    mov [RES + 148], eax
    mov eax, [HENV + 12]
    mov [RES + 152], eax
    mov eax, [HENV + 16]
    mov [RES + 156], eax
    mov eax, [HENV + 20]
    mov [RES + 160], eax
    mov eax, [HENV + 24]
    mov [RES + 164], eax
%ifdef RAW
    mov eax, [caseno + CODE_BASE]
    cmp eax, RAW
    jne .noraw
    xor esi, esi
.raw:
    mov eax, [RES + esi]
    out DATA_PORT, eax
    add esi, 4
    cmp esi, 168
    jb .raw
.noraw:
%endif
    xor esi, esi
    xor eax, eax
.h: rol eax, 5
    xor eax, [RES + esi]
    add eax, 0x1E3779B9
    add esi, 4
    cmp esi, 168
    jb .h
    out DATA_PORT, eax
    ret
align 4
caseno: dd 0

; sequences used as one argument below
%macro SEQ1 0
    push ebx
    pop eax
%endmacro
%macro SEQ2 0
    jmp short $ + 3
    nop
%endmacro
%macro SEQ3 0
    fnstenv [STO + 0x10]
    mov eax, [STO + 0x1C]
    xor eax, [STO + 0x24]
%endmacro
%macro SEQ4 0
    cmp ebx, [VALS + 4]
    jz $ + 3
    inc eax
%endmacro
%macro SEQ5 0
    nop
    fchs
%endmacro
%macro SEQ6 0
    fxch st1
    fmul dword [VALS + 8]
%endmacro
%macro SEQ7 0
    mov eax, [VALS]
    fchs
%endmacro
%macro SEQ8 0
    fld dword [VALS]
    fmul dword [VALS + 4]
    fld dword [VALS + 8]
    fmul dword [VALS + 12]
    faddp st1, st0
%endmacro
%macro SEQ9 0
    fxch st2
    fsub dword [VALS + 16]
    fxch st1
    fstp dword [STO + 4]
%endmacro
%macro SEQ10 0
    fdiv st0, st1
    fxch st2
%endmacro
%macro SEQ11 0
    fdiv st0, st1
    fxch st2
    fmul st0, st1
%endmacro
%macro SEQ12 0
    fdiv st0, st1
    fadd dword [VALS + 4]
    fmul dword [VALS + 8]
%endmacro
%macro SEQ13 0
    fdiv st0, st1
    fadd dword [VALS + 4]
    fmul dword [VALS + 8]
    fsub dword [VALS + 12]
%endmacro
%macro SEQ14 0
    fsqrt
    fstp dword [STO + 8]
%endmacro
%macro SEQ15 0
    push edi
    pop edi
%endmacro
%macro SEQ16 0
    fld1
    fldz
    fldpi
%endmacro
%macro SEQ17 0
    fstp st0
    fstp st0
    fstp st0
    fstp st0
    fstp st0
%endmacro
%macro SEQ18 0
    fstp st0
    fstp st0
    fstp st0
    fstp st0
%endmacro
%macro SEQ19 0
    mov word [STO + 12], 0x0360
    fldcw [STO + 12]
%endmacro
%macro SEQ20 0
    mov word [STO + 12], 0x0360
    fldcw [STO + 12]
    fadd dword [VALS + 8]
    fldcw [CWV]
%endmacro
%macro SEQ21 0
    pushfd
    or dword [esp], 0x100
    popfd
%endmacro
%macro SEQ22 0
    fxch st1
    fld dword [VALS]
    fmul dword [VALS + 4]
    pushfd
    and dword [esp], 0xFFFFFEFF
    popfd
    nop
%endmacro
; CASE before, instruction, after
%macro CASE 3
    inc dword [CODE_BASE + caseno]
    mov ecx, 8
%%l:
    call setup
    mov edx, ebx
    lea esi, [edi + 4]
    mov eax, edx
    %1
    %2
    %3
    call report
    dec ecx
    jnz %%l
%endmacro

%macro ALLAFTER 2
    CASE {%1}, {%2}, {fxch st1}
    CASE {%1}, {%2}, {fchs}
    CASE {%1}, {%2}, {fld1}
    CASE {%1}, {%2}, {fadd st0, st2}
    CASE {%1}, {%2}, {faddp st2, st0}
    CASE {%1}, {%2}, {fmul dword [VALS + 8]}
    CASE {%1}, {%2}, {fld dword [VALS + 12]}
    CASE {%1}, {%2}, {fild dword [VALS + 0x34]}
    CASE {%1}, {%2}, {fstp dword [STO]}
    CASE {%1}, {%2}, {fst dword [STO + 4]}
    CASE {%1}, {%2}, {fstp qword [STO]}
    CASE {%1}, {%2}, {fstp tword [STO]}
    CASE {%1}, {%2}, {fistp dword [STO]}
    CASE {%1}, {%2}, {fnstsw ax}
    CASE {%1}, {%2}, {fnstcw [STO]}
    CASE {%1}, {%2}, {fldcw [CWV]}
    CASE {%1}, {%2}, {fwait}
    CASE {%1}, {%2}, {fld qword [CODE_BASE + qv]}
    CASE {%1}, {%2}, {fld tword [CODE_BASE + tv]}
    CASE {%1}, {%2}, {fiadd word [VALS + 0x34]}
    CASE {%1}, {%2}, {fcompp}
    CASE {%1}, {%2}, {mov eax, [VALS]}
    CASE {%1}, {%2}, {mov eax, ebx}
    CASE {%1}, {%2}, {add eax, [VALS + 4]}
    CASE {%1}, {%2}, {SEQ1}
    CASE {%1}, {%2}, {mov [STO + 8], ebx}
    CASE {%1}, {%2}, {SEQ2}
    CASE {%1}, {%2}, {SEQ3}
    CASE {%1}, {%2}, {fninit}
    CASE {%1}, {%2}, {fnclex}
    CASE {%1}, {%2}, {fsqrt}
    CASE {%1}, {%2}, {inc dword [STO + 8]}
    CASE {%1}, {%2}, {SEQ4}
    CASE {%1}, {%2}, {SEQ5}
    CASE {%1}, {%2}, {SEQ6}
    CASE {%1}, {%2}, {SEQ7}
%endmacro

%macro SOMEAFTER 2
    CASE {%1}, {%2}, {fxch st1}
    CASE {%1}, {%2}, {faddp st1, st0}
    CASE {%1}, {%2}, {fmul dword [VALS + 8]}
    CASE {%1}, {%2}, {fstp dword [STO]}
    CASE {%1}, {%2}, {fstp qword [STO]}
    CASE {%1}, {%2}, {fnstsw ax}
    CASE {%1}, {%2}, {fldcw [CWV]}
    CASE {%1}, {%2}, {mov eax, [VALS]}
    CASE {%1}, {%2}, {SEQ8}
    CASE {%1}, {%2}, {SEQ9}
%endmacro

; the special operands: OPV instruction: each of 16 values, each followed by FXCH and by FCHS
%macro OPV 1
    inc dword [CODE_BASE + caseno]
    mov ecx, 16
%%l:
    push ecx
    mov ecx, 8
    call setup
    pop ecx
    lea edi, [VALS + 0x3C + ecx * 4]
    mov edx, ebx
    mov eax, edx
    %1
    fxch st1
    fmul dword [VALS + 8]
    call report
    push ecx
    mov ecx, 8
    call setup
    pop ecx
    lea edi, [VALS + 0x3C + ecx * 4]
    mov edx, ebx
    mov eax, edx
    %1
    fchs
    fxch st2
    call report
    dec ecx
    jnz %%l
%endmacro

; FILLST n: n more values on the stack (5 there): 3 fill it; a negative number empties it
%macro DROPS 1
    %rep %1
    fstp st0
    %endrep
%endmacro

cases:
    ALLAFTER {nop}, {fld dword [es:edi]}
    ALLAFTER {nop}, {fmul dword [es:edi]}
    ALLAFTER {nop}, {fisub dword [es:edi]}
    SOMEAFTER {nop}, {fild dword [es:edi]}
    SOMEAFTER {nop}, {fcomp dword [es:edi]}
    SOMEAFTER {nop}, {fidivr dword [es:edi]}
    SOMEAFTER {nop}, {ficom dword [es:edi]}
    SOMEAFTER {fdiv st0, st1}, {fld dword [es:edi]}
    SOMEAFTER {fdiv st0, st1}, {fadd dword [es:edi]}
    SOMEAFTER {SEQ10}, {fld dword [es:edi]}
    SOMEAFTER {SEQ10}, {fsubr dword [es:edi]}
    SOMEAFTER {SEQ11}, {fld dword [es:edi]}
    SOMEAFTER {SEQ11}, {fmul dword [es:edi]}
    SOMEAFTER {SEQ12}, {fadd dword [es:edi]}
    SOMEAFTER {SEQ13}, {fadd dword [es:edi]}
    SOMEAFTER {SEQ14}, {fld dword [es:edi]}
    SOMEAFTER {fstp dword [STO + 8]}, {fld dword [STO + 8]}
    SOMEAFTER {fstp dword [STO + 8]}, {fadd dword [es:edi]}
    SOMEAFTER {mov [STO + 8], edx}, {fild dword [STO + 8]}
    SOMEAFTER {mov [STO + 9], dl}, {fild dword [STO + 8]}
    SOMEAFTER {mov eax, [VALS + 0x10]}, {fld dword [es:edi]}
    SOMEAFTER {add eax, [VALS + 0x10]}, {fmul dword [es:edi]}
    SOMEAFTER {fldcw [CWV]}, {fadd dword [es:edi]}
    SOMEAFTER {fnstsw ax}, {fadd dword [es:edi]}
    SOMEAFTER {fld qword [CODE_BASE + qv]}, {fadd dword [es:edi]}
    SOMEAFTER {fld tword [CODE_BASE + tv]}, {fadd dword [es:edi]}
    SOMEAFTER {fiadd word [VALS + 0x34]}, {fadd dword [es:edi]}
    SOMEAFTER {add edi, 0}, {fadd dword [es:edi]}
    SOMEAFTER {SEQ15}, {fadd dword [es:edi]}
    OPV {fld dword [edi]}
    OPV {fadd dword [edi]}
    OPV {fmul dword [edi]}
    OPV {fdiv dword [edi]}
    OPV {fcom dword [edi]}
    OPV {fild dword [edi]}
    OPV {fimul dword [edi]}
    ; the stack full (C1 and the invalid bit), then empty
    CASE {SEQ16}, {fld dword [es:edi]}, {fxch st1}
    CASE {SEQ16}, {fild dword [es:edi]}, {fadd dword [VALS]}
    CASE {SEQ17}, {fadd dword [es:edi]}, {fxch st1}
    CASE {SEQ18}, {fadd dword [es:edi]}, {fxch st1}
    ; exceptions unmasked (none comes): the former way; then masked again
    CASE {SEQ19}, {fadd dword [es:edi]}, {fmul dword [VALS + 8]}
    CASE {SEQ20}, {fadd dword [es:edi]}, {fmul dword [VALS + 8]}
    ; single steps
    CASE {SEQ21}, {fadd dword [es:edi]}, {SEQ22}

    ; runs: sums of products over an array, as a program does them (40 turns: in the cache or not, aligned or not)
    fninit
    mov dword [COLDP], COLD + 0x4000
    mov ebp, 40
run:
    mov edi, COLD + 0x4000
    mov eax, ebp
    and eax, 7
    cmp eax, 3
    ja .al
    add edi, eax
.al:
    mov eax, ebp
    shl eax, 5
    add edi, eax
    fldz
    mov ecx, 6
.r: fld dword [edi]
    fmul dword [edi + 0x100]
    fld dword [edi + 4]
    fmul dword [edi + 0x104]
    fld dword [edi + 8]
    fmul dword [edi + 0x108]
    fxch st2
    faddp st1, st0
    faddp st1, st0
    faddp st1, st0
    fld dword [edi + 12]
    fld st0
    fmul dword [VALS + 0x1C]
    fxch st1
    fmul dword [VALS + 0x2C]
    fxch st1
    fadd dword [VALS + 4]
    fxch st1
    fsub dword [VALS + 8]
    fxch st1
    fstp dword [STO]
    fstp dword [STO + 4]
    fild dword [STO]
    fidiv dword [VALS + 0x34]
    fistp dword [STO + 8]
    fadd dword [STO + 4]
    add edi, 16
    dec ecx
    jnz .r
    fstp qword [STO]
    mov eax, [STO]
    out DATA_PORT, eax
    mov eax, [STO + 4]
    out DATA_PORT, eax
    mov eax, [STO + 8]
    out DATA_PORT, eax
    dec ebp
    jnz run

    mov eax, [CODE_BASE + caseno]
    out DATA_PORT, eax
    mov al, 1
    out STATUS_PORT, al
    hlt
    jmp $
