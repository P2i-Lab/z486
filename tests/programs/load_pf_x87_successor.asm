; load_pf_x87_successor.asm - an x87 instruction right behind a load that faults
;
; A direct load whose page was made not present (PTE cleared, INVLPG) misses
; and faults. The x87 instruction behind it must not have reached the FPU yet:
; the restarted load and the FCHS run once each, so FLD1, FCHS leaves -1.0.
; The first case runs right after INVLPG; cases 9-13 run the same in running
; code (straight runs and a loop, a load then FCHS each time, one load in the
; run touching a page made not present well before). Then a loop of
; present-page pairs (a load, a register-only op or a Jcc that falls through,
; each followed by an x87 instruction) checks the results the x87ds rule
; computes when it does take those slots. P2i Lab (x87ds, the Fast core): a
; direct x87 instruction never takes a load's first word;
; +p2i_x87ds_break=2 (a broken version, simulation only) lets it, and an FCHS
; runs twice (2026-12-09: the first case alone did not see it, the load right
; after INVLPG does not issue from the load pipe; cases 9-16 were added:
; page faults in running code, a limit fault, a split load).

BITS 32
ORG 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODE_BASE   equ 0x00010000
DATA        equ 0x00020000
DATA_PTE    equ 0x00001000 + (DATA >> 12) * 4
PT          equ 0x00001000
DATA2       equ 0x00021000             ; one free page after each: the handler maps two pages
DATA3       equ 0x00023000
DATA4       equ 0x00025000
DATA5       equ 0x00027000
DATA6       equ 0x00029000
DATA7       equ 0x0002B000
LOW         equ 0x00000800             ; inside the 4 KB limit of selector 18h
VAL1        equ 0x11223344

align 8
gdt:
    dq 0
    dq 0x00cf9b010000ffff     ; 0x08: code, base 0x00010000
    dq 0x00cf93000000ffff     ; 0x10: data, base 0
    dq 0x0040930000000fff     ; 0x18: data, base 0, limit 0FFFh (bytes)
gdt_end:

gdt_desc:
    dw gdt_end - gdt - 1
    dd CODE_BASE + gdt

pf_handler:
    push eax
    inc dword [CODE_BASE + pf_count]
    cmp dword [CODE_BASE + pf_count], 1
    jne .map
    mov eax, cr2
    mov [CODE_BASE + pf_cr2], eax
    mov eax, [esp + 8]                  ; faulting EIP
    mov [CODE_BASE + pf_eip], eax
.map:
    mov eax, cr2                        ; make the faulting page and the next one present
    shr eax, 12                         ; (a split access may report either page)
    or dword [PT + eax * 4], 1
    or dword [PT + eax * 4 + 4], 1
    pop eax
    add esp, 4                          ; discard #PF error code
    iretd

gp_handler:                             ; case 15: a limit fault on ES, load a flat ES and restart
    push eax
    inc dword [CODE_BASE + gp_count]
    mov ax, 0x10
    mov es, ax
    pop eax
    add esp, 4                          ; discard #GP error code
    iretd

align 8
idt:
    times 13 dq 0
    dw gp_handler
    dw 0x0008
    db 0
    db 0x8e
    dw 0
    dw pf_handler
    dw 0x0008
    db 0
    db 0x8e
    dw 0
idt_end:

idt_desc:
    dw idt_end - idt - 1
    dd CODE_BASE + idt

align 4
pf_count: dd 0
pf_cr2:   dd 0
pf_eip:   dd 0
gp_count: dd 0
one_f:    dd 0x3F800000                 ; 1.0
two_f:    dd 0x40000000                 ; 2.0
half_f:   dd 0x3F000000                 ; 0.5

times 0x200 - ($ - $$) db 0x90
start:
    cli
    lgdt [cs:gdt_desc]
    lidt [cs:idt_desc]
    mov esp, 0x38000
    fninit
    fld1
    mov ebp, DATA
    mov dword [ebp + 0x10], VAL1
    and dword [DATA_PTE], 0xFFFFFFFE
    invlpg [DATA]

load1:
    mov eax, [ebp + 0x10]
    fchs
    mov ecx, 8
.settle:
    dec ecx
    jnz .settle
    fstp dword [ebp + 0x20]

    mov edx, 1
    cmp dword [DATA + 0x20], 0xBF800000     ; -1.0: one FCHS
    jne fail
    mov edx, 2
    cmp eax, VAL1
    jne fail
    mov edx, 3
    cmp dword [CODE_BASE + pf_count], 1
    jne fail
    mov edx, 4
    cmp dword [CODE_BASE + pf_cr2], DATA + 0x10
    jne fail
    mov edx, 5
    cmp dword [CODE_BASE + pf_eip], load1
    jne fail

    ; Cases 9-13: loads that fault in running code. Five pages made not
    ; present here, well before they are touched; each case touches one.
    ; Every load is followed by FCHS and each case has an even number of
    ; FCHS, so ST(0) must come back to +1.0 (an FCHS run twice leaves -1.0).
    and dword [PT + (DATA2 >> 12) * 4], 0xFFFFFFFE
    invlpg [DATA2]
    and dword [PT + (DATA3 >> 12) * 4], 0xFFFFFFFE
    invlpg [DATA3]
    and dword [PT + (DATA4 >> 12) * 4], 0xFFFFFFFE
    invlpg [DATA4]
    and dword [PT + (DATA5 >> 12) * 4], 0xFFFFFFFE
    invlpg [DATA5]
    and dword [PT + (DATA6 >> 12) * 4], 0xFFFFFFFE
    invlpg [DATA6]
    and dword [PT + (DATA7 >> 12) * 4], 0xFFFFFFFE
    invlpg [DATA7]
    fninit
    mov esi, CODE_BASE + two_f              ; a present page
    xor ebx, ebx
    mov ecx, 16
.warm:
    add ebx, ecx
    dec ecx
    jnz .warm

    ; case 9: MOV r32, m32 then FCHS, the third load faults (DATA2)
    mov edi, DATA2 + 0x10
    fld1
    mov eax, [esi]
    fchs
    mov eax, [esi]
    fchs
    mov eax, [edi]
    fchs
    mov eax, [esi]
    fchs
    fstp dword [DATA + 0x50]
    ; case 10: MOVZX r32, m8 then FCHS, the third load faults (DATA3)
    mov edi, DATA3 + 0x10
    fld1
    movzx eax, byte [esi + 3]
    fchs
    movzx eax, byte [esi + 3]
    fchs
    movzx eax, byte [edi + 3]
    fchs
    movzx eax, byte [esi + 3]
    fchs
    fstp dword [DATA + 0x54]
    ; case 11: ADD r32, m32 (a load into the ALU) then FCHS, the third load faults (DATA4)
    mov edi, DATA4 + 0x10
    fld1
    add eax, [esi]
    fchs
    add eax, [esi]
    fchs
    add eax, [edi]
    fchs
    add eax, [esi]
    fchs
    fstp dword [DATA + 0x58]
    ; case 12: a loop, a load then FCHS each turn; turn 5 (ECX = 8) loads from DATA5
    fld1
    mov ecx, 12
.c12:
    mov edi, esi
    cmp ecx, 8
    jne .c12a
    mov edi, DATA5 + 0x10
.c12a:
    mov eax, [edi]
    fchs
    dec ecx
    jnz .c12
    fstp dword [DATA + 0x5C]
    ; case 13: the loop of the present-page pairs below, a byte load then FCHS;
    ; turn 9 (ECX = 8) loads from DATA6
    fld1
    mov ecx, 16
.c13:
    mov edi, esi
    cmp ecx, 8
    jne .c13a
    mov edi, DATA6 + 0x10
.c13a:
    movzx eax, byte [edi + 3]
    fchs
    add ebx, 3
    dec ecx
    jnz .c13
    fstp dword [DATA + 0x60]

    mov edx, 9
    cmp dword [DATA + 0x50], 0x3F800000     ; +1.0
    jne fail
    mov edx, 10
    cmp dword [DATA + 0x54], 0x3F800000
    jne fail
    mov edx, 11
    cmp dword [DATA + 0x58], 0x3F800000
    jne fail
    mov edx, 12
    cmp dword [DATA + 0x5C], 0x3F800000
    jne fail
    mov edx, 13
    cmp dword [DATA + 0x60], 0x3F800000
    jne fail
    mov edx, 14
    cmp dword [CODE_BASE + pf_count], 6     ; load1 and cases 9-13, one fault each
    jne fail

    ; case 15: ES-relative loads, the third one beyond the 4 KB limit of
    ; selector 18h: #GP, the handler loads a flat ES and the load restarts
    mov ax, 0x18
    mov es, ax
    mov esi, LOW
    mov edi, 0x2000
    mov ecx, 16
.warm2:
    add ebx, ecx
    dec ecx
    jnz .warm2
    fld1
    mov eax, [es:esi]
    fchs
    mov eax, [es:esi]
    fchs
    mov eax, [es:edi]
    fchs
    mov eax, [es:esi]
    fchs
    fstp dword [DATA + 0x64]
    ; case 16: a dword across a page end, its second page (DATA7) not present
    mov esi, CODE_BASE + two_f
    mov edi, DATA7 - 2
    fld1
    mov eax, [esi]
    fchs
    mov eax, [esi]
    fchs
    mov eax, [edi]
    fchs
    mov eax, [esi]
    fchs
    fstp dword [DATA + 0x68]

    mov edx, 15
    cmp dword [DATA + 0x64], 0x3F800000
    jne fail
    mov edx, 16
    cmp dword [DATA + 0x68], 0x3F800000
    jne fail
    mov edx, 17
    cmp dword [CODE_BASE + gp_count], 1
    jne fail
    mov edx, 18
    cmp dword [CODE_BASE + pf_count], 7
    jne fail

    ; Present-page pairs, 16 turns: each turn multiplies ST(0) by 2.0 (a byte load,
    ; then FMUL m32), by 0.5 (a register-only op, then FMUL m32 through EDI) and
    ; by 1.0 (a Jcc that falls through, then FMUL m32), and swaps two values
    ; (ADD, then FXCH twice). ST(0) stays 3.0, ST(1) 7.0.
    fninit
    mov dword [DATA + 0x30], 0x40E00000     ; 7.0
    mov dword [DATA + 0x34], 0x40400000     ; 3.0
    fld dword [DATA + 0x30]
    fld dword [DATA + 0x34]
    mov esi, CODE_BASE + two_f
    mov edi, CODE_BASE + half_f
    mov ecx, 16
    xor ebx, ebx
.turn:
    movzx eax, byte [esi + 3]             ; 40h (the top byte of 2.0)
    fmul dword [esi]
    add ebx, 3
    fmul dword [edi]
    cmp ecx, 100
    je fail
    fmul dword [CODE_BASE + one_f]
    add ebx, eax
    fxch st1
    sub ebx, 2
    fxch st1
    dec ecx
    jnz .turn
    fstp dword [DATA + 0x40]
    fstp dword [DATA + 0x44]

    mov edx, 6
    cmp dword [DATA + 0x40], 0x40400000     ; 3.0
    jne fail
    mov edx, 7
    cmp dword [DATA + 0x44], 0x40E00000     ; 7.0
    jne fail
    mov edx, 8
    cmp ebx, 16 * (3 + 0x40 - 2)
    jne fail
    mov al, 1
    out STATUS_PORT, al
    hlt

fail:
    mov eax, edx
    out DATA_PORT, eax
    mov al, 0xff
    out STATUS_PORT, al
    hlt

times 0x800 - ($ - $$) db 0
