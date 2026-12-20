; p2i_dtc.asm (P2i Lab, 2026-12-16): the first instruction at the target of a relative branch. The Fast core keeps it decoded
; (dtc: decoder.sv, DECODED TARGETS), so it runs one clock earlier, in the branch's own last clock.
;   1 the instructions below (the table "forms"), written at 16 places of a line and at 4 places before a page's end, reached by six
;     kinds of relative branches (JMP, Jcc, CALL, LOOP, near and short) behind 17 kinds of instructions, three times each: every
;     register, the flags, 64 bytes of memory, the x87's state and the fault that it raised, against the same reached by an
;     indirect jump
;   2 the same with the operand's page absent (#PF once, then the instruction again)
;   3 the same under the trap flag, the addresses of the traps included
;   4 random targets: eight branches to 64 lines of one-byte instructions, four lines to each index; the lines and the targets
;     change now and then
;   5 the instruction changed just before the branch, 0 to 6 NOPs away, by eight kinds of stores, at 11 places in its line
;   6 the same bytes run as 16-bit and as 32-bit code
;   7 a target beyond the code segment's limit, or an instruction that crosses it, kept in a longer segment of the same base
;   8 an instruction breakpoint on the target
;   9 the same bytes in protected mode and in virtual 8086 mode (ARPL: #UD there)
;  10 part 1's instructions again, behind a Jcc whose flags the instruction just in front makes (49 of them, shifts among them: on the
;     486 core the Jcc runs its microcode there, its redirection comes later), or behind JECXZ; one time out of four under the trap flag
; Port E4: each part's number as it begins; part 7's faults; at the end the number of checks, 11, the number of #PF and of
; traps; after a failure: the part, the case (form, place, kind, turn), the word's number, the word found, the one expected.
; Status port E0: 01 pass, FF fail. +p2i_dtc_off must give the same words; +p2i_dtc_break=1 to 5 must fail.
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODEB   equ 0x00010000
PTAB    equ 0x00001000
VAR     equ 0x00030000
V_PART  equ VAR + 0x00
V_N     equ VAR + 0x04
V_RND   equ VAR + 0x08
V_PF    equ VAR + 0x0C
V_DB    equ VAR + 0x10
V_FORM  equ VAR + 0x14                  ; part 1 to 3: the form's number, its address
V_FP    equ VAR + 0x18
V_PLACE equ VAR + 0x1C                  ; the place's number, its linear address
V_P     equ VAR + 0x20
V_KIND  equ VAR + 0x24
V_BEF   equ VAR + 0x28
V_TURN  equ VAR + 0x2C
V_FL    equ VAR + 0x30                  ; the flags before
V_ESP   equ VAR + 0x34
V_GO    equ VAR + 0x38                  ; offset of the code that leads to the branch
V_PO    equ VAR + 0x3C                  ; offset of the place
V_OUT   equ VAR + 0x40                  ; where the state goes
V_BACK  equ VAR + 0x44                  ; holds the offset of "back"
V_SUB   equ VAR + 0x48                  ; holds the offset of a routine
V_SEL   equ VAR + 0x4C                  ; a data selector
V_FAR   equ VAR + 0x50                  ; a far pointer
V_FARC  equ VAR + 0x58                  ; a far pointer to "back"
V_PEND  equ VAR + 0x60                  ; what follows the form: the bytes of its JMP back
V_T     equ VAR + 0x64                  ; scratch
V_MODE  equ VAR + 0x68
V_FLA   equ VAR + 0x348                 ; the flags that a Jcc sees; the trap flag on
V_TFX   equ VAR + 0x34C
V_TFH   equ VAR + 0x70                  ; the state's part that the handlers write: traps' hash and number, fault, error code, address
REGS    equ VAR + 0x80                  ; EAX ECX EDX EBP ESI (what the code begins with)
MEMI    equ VAR + 0xC0                  ; 64 bytes of memory, as before
SAVA    equ VAR + 0x100                 ; the state by the indirect jump: PUSHFD, PUSHAD, the five words, 64 bytes, the x87
SAVB    equ VAR + 0x200
NST     equ 9 + 5 + 16
KTAB    equ VAR + 0x400                 ; part 4: the 64 lines' contents: kind, kind of the last byte (8: RET)
LTAB    equ VAR + 0x500                 ;   the eight branches' targets
PAGE1   equ 0x00060000                  ; the operand: two pages (frames 58h and 5Bh)
CODE2   equ 0x00050000                  ; the code written by the program: 4 pages
CO      equ CODE2 - CODEB
FMASK   equ 0x08D5
STK     equ 0x0000F000
TSSL    equ 0x0000E000

start:
    mov esp, STK
    cld
    lgdt [CODEB + gdtr]
    lidt [CODEB + idtr]
    mov ax, 0x58
    ltr ax
    fninit
    mov edi, VAR
    mov ecx, 0x180
    xor eax, eax
    rep stosd
    mov dword [V_RND], 0x3456789
    mov dword [PTAB + 0x60 * 4], 0x00058007
    mov dword [PTAB + 0x61 * 4], 0x0005B007
    mov eax, cr3
    mov cr3, eax
    mov dword [V_BACK], back
    mov dword [V_SUB], subr
    mov dword [V_SEL], 0x10
    mov dword [V_FAR], 0x12345678
    mov dword [V_FAR + 4], 0x10
    mov dword [V_FARC], back
    mov dword [V_FARC + 4], 0x08
    mov dword [TSSL + 4], STK - 0x800
    mov dword [TSSL + 8], 0x10
    mov dword [TSSL + 0x64], 0x00680000
    inc dword [V_PART]

; ---- 1 to 3 ----
p1: call part
    xor eax, eax
    cmp dword [V_PART], 3
    sete al
    mov [V_TFX], eax
    mov dword [V_FORM], 0
    mov dword [V_FP], CODEB + forms
.f: mov dword [V_PLACE], 0
.p: mov eax, [V_PART]                   ; part 1: five of the places; 2 and 3: one
    mov ecx, [V_FORM]
    mov edx, [V_PLACE]
    dec eax
    jnz .q
    lea eax, [ecx + edx]
    test al, 3
    jnz near .n
    jmp .r
.q: lea eax, [ecx + edx * 8]
    sub eax, edx
    and eax, 15
    cmp eax, 3
    jne near .n
.r: movzx edi, word [CODEB + cplace + edx * 2]
    add edi, CODE2
    mov [V_P], edi
    lea eax, [edi - CODEB]
    mov [V_PO], eax
    mov eax, edx                        ; the kind of branch, what stands in front of it
    shr eax, 2
    add eax, ecx
    add eax, [V_PART]
    xor edx, edx
    mov esi, 6
    div esi
    mov [V_KIND], edx
    mov eax, [V_PLACE]
    shr eax, 2
    imul eax, eax, 7
    lea eax, [eax + ecx * 2]
    add eax, ecx
    add eax, [V_PART]
    xor edx, edx
    mov esi, NBEF
    div esi
    mov [V_BEF], edx
    mov esi, [V_FP]                     ; the form to its place, JMP back behind it
    movzx ecx, byte [esi]
    inc esi
    rep movsb
    mov byte [edi], 0xE9
    mov eax, back + CODEB - 5
    sub eax, edi
    mov [edi + 1], eax
    call newst                          ; registers, memory, flags
    call mkref                          ; the code with the indirect jump, the code with the branch
    push dword [V_GO]
    call mkrel
    pop eax
    xchg eax, [V_GO]
    push eax
    mov dword [V_OUT], SAVA             ; the first once
    mov dword [V_TURN], 0
    call run
    pop dword [V_GO]                    ; the second three times
    mov dword [V_OUT], SAVB
.t: inc dword [V_TURN]
    call run
    call cmpst
    cmp dword [V_TURN], 3
    jb .t
.n: inc dword [V_PLACE]
    cmp dword [V_PLACE], (cplacee - cplace) / 2
    jb near .p
    inc dword [V_FORM]
    mov esi, [V_FP]
    movzx ecx, byte [esi]
    lea esi, [esi + ecx + 1]
    mov [V_FP], esi
    cmp esi, CODEB + formse
    jb near .f
    inc dword [V_PART]
    cmp dword [V_PART], 4
    jb near p1

; ---- 4 ----
    call part
    xor ebx, ebx                        ; the 64 lines: 16 in each of four pages
.a: call newline
    inc ebx
    cmp ebx, 64
    jb .a
    xor ebx, ebx
.b: call newtgt                         ; the eight branches
    inc ebx
    cmp ebx, 8
    jb .b
    mov dword [V_TURN], 0
.c: call rand
    mov ebx, eax
    and ebx, 7
    test eax, 0x78
    jnz .d
    call newtgt
    jmp .e
.d: test eax, 0xF80
    jnz .e
    shr eax, 12
    push ebx
    mov ebx, eax
    and ebx, 63
    call newline
    pop ebx
.e: mov esi, [LTAB + ebx * 4]           ; what its target gives: the registers EAX ECX EDX EBP, one step for each byte
    push ebx
    xor eax, eax
    xor ecx, ecx
    xor edx, edx
    xor ebp, ebp
    mov ebx, esi
    shr ebx, 4
    and esi, 15
.g: movzx edi, byte [KTAB + ebx * 2]
    cmp esi, 15
    jne .h
    movzx edi, byte [KTAB + ebx * 2 + 1]
.h: cmp edi, 8
    je .j
    call step
    inc esi
    cmp esi, 16
    jb .g
    xor esi, esi                        ; on into the next line (a page's last one: to its first)
    lea edi, [ebx + 1]
    test edi, 15
    jnz .i
    sub edi, 16
.i: mov ebx, edi
    jmp .g
.j: mov [V_T], eax
    pop ebx
    push ecx
    push edx
    push ebp
    xor eax, eax
    xor ecx, ecx
    xor edx, edx
    xor ebp, ebp
    mov esi, ebx
    shl esi, 4
    add esi, CODE2 + 0xE00 - CODEB
    call esi
    cmp eax, [V_T]
    jne near .x0
    pop eax
    cmp ebp, eax
    jne near .x3
    pop eax
    cmp edx, eax
    jne near .x2
    pop eax
    cmp ecx, eax
    jne near .x1
    inc dword [V_N]
    inc dword [V_TURN]
    cmp dword [V_TURN], 3000
    jb near .c
    inc dword [V_PART]
    jmp p5
.x0: mov edx, [V_T]
    jmp bad
.x1: mov edx, eax
    mov eax, ecx
    jmp bad
.x2: xchg eax, edx
    jmp bad
.x3: mov edx, eax
    mov eax, ebp
    jmp bad

; ---- 5 ----
p5: call part
    mov ax, ds
    mov es, ax
    xor ebx, ebx                        ; BL the place 0 to 10, BH the NOPs, 23:16 the kind of store
.a: movzx edi, bl
    add edi, CODE2 + 0x240              ; MOV EAX, imm32; RET
    mov [V_P], edi
    mov byte [edi], 0xB8
    mov dword [edi + 1], 0x11111111
    mov byte [edi + 5], 0xC3
    mov edi, CODE2 + 0x400              ; CALL there; RET
    mov byte [edi], 0xE8
    mov eax, [V_P]
    sub eax, CODE2 + 0x405
    mov [edi + 1], eax
    mov byte [edi + 5], 0xC3
    mov eax, ebx                        ; the store, the NOPs, CALL, RET
    shr eax, 16
    mov edx, [CODEB + sts + eax * 4]
    lea esi, [CODEB + edx + 1]
    movzx ecx, byte [esi - 1]
    mov edi, CODE2 + 0x500
    rep movsb
    movzx ecx, bh
    mov al, 0x90
    rep stosb
    mov byte [edi], 0xE8
    mov eax, [V_P]
    sub eax, edi
    sub eax, 5
    mov [edi + 1], eax
    mov byte [edi + 5], 0xC3
    mov esi, 4                          ; kept and used
.b: xor eax, eax
    mov edx, CODE2 + 0x400 - CODEB
    call edx
    cmp eax, 0x11111111
    mov edx, 0x11111111
    jne near bad
    dec esi
    jnz .b
    mov edi, [V_P]                      ; now with the store in front
    call rand
    or eax, 0x01010101
    mov ecx, eax
    xor eax, eax
    xor edx, edx
    mov esi, CODE2 + 0x500 - CODEB
    call esi
    mov esi, [V_P]                      ; what stands there now: MOV EAX or MOV EDX, the constant
    cmp byte [esi], 0xBA
    jne .c
    xchg eax, edx
.c: mov edx, [esi + 1]
    cmp eax, edx
    jne near bad
    inc dword [V_N]
    add bh, 1
    cmp bh, 7
    jb near .a
    mov bh, 0
    add ebx, 0x10000
    mov eax, ebx
    shr eax, 16
    cmp eax, (stse - sts) / 4
    jb near .a
    and ebx, 0xFF
    inc bl
    cmp bl, 11
    jb near .a
    inc dword [V_PART]

; ---- 6 ----
p6: call part
    xor ebx, ebx                        ; the place
.a: mov eax, ebx                        ; three patterns
    xor edx, edx
    mov ecx, 3
    div ecx
    mov [V_T], edx
    lea edi, [ebx + CODE2 + 0x220]
    mov [V_P], edi
    imul esi, edx, 12
    add esi, CODEB + pat
    mov ecx, 8
    rep movsb
    mov edi, CODE2 + 0x1E0              ; JMP SHORT there
    mov byte [edi], 0xEB
    mov eax, [V_P]
    sub eax, CODE2 + 0x1E2
    mov [edi + 1], al
    mov dword [V_TURN], 0
.b: call rand
    mov ecx, eax                        ; the mode: ECX bit 0 (16-bit code: 1); two times out of three the one before
    shr eax, 8
    xor edx, edx
    mov esi, 3
    div esi
    test edx, edx
    jz .c
    mov ecx, [V_MODE]
.c: and ecx, 1
    mov [V_MODE], ecx
    call rand
    mov [REGS], eax
    mov edx, [V_T]                      ; what it must give
    shl edx, 1
    or edx, ecx
    call [CODEB + pexp + edx * 4]
    push eax
    mov eax, [REGS]
    cmp dword [V_MODE], 0
    jne .d
    push dword 0x08
    push dword .r
    jmp 0x38:0x1E0
.d: push word 0x08
    push word .r
    jmp 0x30:0x1E0
.r: pop edx
    cmp eax, edx
    jne near bad
    inc dword [V_N]
    inc dword [V_TURN]
    cmp dword [V_TURN], 24
    jb .b
    inc ebx
    cmp ebx, 9
    jb near .a
    inc dword [V_PART]

; ---- 7 ----
p7: call part
    xor ebx, ebx
.a: mov edi, CODE2 + 0x200              ; ADD EAX, imm32; RETF at the place; the branch at 1E0h
    movzx eax, byte [CODEB + lplace + ebx]
    add edi, eax
    mov [V_P], edi
    mov byte [edi], 0x05
    mov dword [edi + 1], 0x01020304
    mov byte [edi + 5], 0xCB
    mov edi, CODE2 + 0x1E0
    mov eax, [V_P]
    sub eax, CODE2 + 0x1E5
    test bl, 1
    jnz .b
    mov byte [edi], 0xE9
    mov [edi + 1], eax
    jmp .c
.b: mov word [edi], 0x850F              ; JNZ near
    dec eax
    mov [edi + 2], eax
.c: mov esi, 4
.d: xor eax, eax
    push dword 0x08
    push dword .r
    or esp, esp
    jmp 0x38:0x1E0
.r: cmp eax, 0x01020304
    mov edx, 0x01020304
    jne near bad
    dec esi
    jnz .d
    mov [V_ESP], esp
    xor eax, eax
    push dword 0x08
    push dword .g
    or esp, esp
    jmp 0x40:0x1E0                      ; the same in a segment that ends at 209h
.g: mov esp, [V_ESP]                    ; (the #GP handler comes here too: EDX the saved EIP)
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    inc dword [V_N]
    inc ebx
    cmp ebx, lplacee - lplace
    jb near .a
    inc dword [V_PART]

; ---- 8 ----
p8: call part
    xor ebx, ebx                        ; the place
.a: lea edi, [ebx + CODE2 + 0x260]
    mov [V_P], edi
    mov dword [edi], 0x0000B8 + (0x345678 << 8)
    mov word [edi + 4], 0xC312          ; MOV EAX, 12345678h; RET
    mov edi, CODE2 + 0x400
    mov byte [edi], 0xE8
    mov eax, [V_P]
    sub eax, CODE2 + 0x405
    mov [edi + 1], eax
    mov byte [edi + 5], 0xC3
    mov esi, 4
.b: cmp esi, 1
    jne .c
    mov eax, [V_P]                      ; the last time with the breakpoint
    mov dr0, eax
    mov eax, 1
    mov dr7, eax
.c: mov dword [V_T], 0
    xor eax, eax
    mov edx, CODE2 + 0x400 - CODEB
    call edx
    mov edx, 0x12345678
    cmp eax, edx
    jne near bad
    dec esi
    jnz .b
    mov eax, [V_T]                      ; the trap's address
    mov edx, [V_P]
    sub edx, CODEB
    cmp eax, edx
    jne near bad
    inc dword [V_N]
    inc ebx
    cmp ebx, 11
    jb near .a
    inc dword [V_PART]

; ---- 9 ----
p9: call part
    xor ebx, ebx
.a: lea edi, [ebx + CODE2 + 0x260]      ; ARPL AX, CX; INC DX; INT 40h
    mov [V_P], edi
    mov dword [edi], 0xCD42C863
    mov byte [edi + 4], 0x40
    mov edi, CODE2 + 0x220              ; JMP SHORT there
    mov byte [edi], 0xEB
    mov eax, [V_P]
    sub eax, CODE2 + 0x222
    mov [edi + 1], al
    mov dword [V_TURN], 0
.b: call rand
    mov ecx, eax                        ; the mode: two times out of three the one before
    shr eax, 8
    xor edx, edx
    mov esi, 3
    div esi
    test edx, edx
    jz .c
    mov ecx, [V_MODE]
.c: and ecx, 1
    mov [V_MODE], ecx
    mov [V_ESP], esp
    mov eax, 0x1234
    mov edx, 0x100
    test ecx, ecx
    mov ecx, 0x3
    jnz .v
    mov esi, 0
    jmp 0x30:0x220
.v: mov dword [TSSL + 4], STK - 0x800
    push dword 0x5000                   ; GS FS DS ES SS ESP EFLAGS CS EIP
    push dword 0x5000
    push dword 0x5000
    push dword 0x5000
    push dword 0x5000
    push dword 0x0F00
    push dword 0x00020002
    push dword 0x5000
    push dword 0x0220
    iretd
.r:                                     ; from INT 40h (or #UD, #GP of virtual 8086 mode), ESI: 1 #UD
    mov edi, 0x1237                     ; protected mode: AX's RPL raised, then INC DX
    mov ebp, 0x101
    cmp dword [V_MODE], 0
    je .k
    mov edi, 0x1234                     ; virtual 8086 mode: #UD
    mov ebp, 0x100
.k: cmp eax, edi
    xchg edx, edi
    jne near bad
    mov eax, edi
    mov edx, ebp
    cmp eax, edx
    jne near bad
    mov eax, esi
    mov edx, [V_MODE]
    cmp eax, edx
    jne near bad
    inc dword [V_N]
    inc dword [V_TURN]
    cmp dword [V_TURN], 24
    jb near p9.b
    inc ebx
    cmp ebx, 12
    jb near p9.a
    inc dword [V_PART]

; ---- 10 ----
p10: call part
    mov dword [V_FORM], 0
    mov dword [V_FP], CODEB + forms
.f: mov dword [V_BEF], NBEF
.p: imul eax, [V_FORM], 7               ; one pair out of sixteen
    add eax, [V_BEF]
    test al, 15
    jnz near .n
    cmp dword [V_BEF], NBEFX            ; (an x87 piece in front of an x87 form: its address would show)
    jb .g
    cmp dword [V_FP], CODEB + formsx
    jae near .n
.g: shr eax, 4
    xor edx, edx
    mov esi, (cplacee - cplace) / 2
    div esi
    mov [V_PLACE], edx
    mov eax, [V_FORM]                   ; Jcc near or short; JECXZ behind XOR ECX, ECX; the trap flag
    shr eax, 1
    mov ecx, eax
    and eax, 1
    add eax, 2
    cmp dword [V_BEF], NBEFC
    jne .k
    mov eax, 6
.k: mov [V_KIND], eax
    xor eax, eax
    test cl, 6
    setz al
    mov [V_TFX], eax
    movzx edi, word [CODEB + cplace + edx * 2]
    add edi, CODE2
    mov [V_P], edi
    lea eax, [edi - CODEB]
    mov [V_PO], eax
    mov esi, [V_FP]                     ; the form to its place, JMP back behind it
    movzx ecx, byte [esi]
    inc esi
    rep movsb
    call jback
    call newst
    mov edi, CODE2 + 0x800              ; the flags that the piece makes
    xor edx, edx
    call bytes
    call jback
    mov dword [V_GO], CODE2 + 0x800 - CODEB
    mov dword [V_OUT], SAVA
    call run
    mov eax, [SAVA + 32]
    mov [V_FLA], eax
    call mkref
    push dword [V_GO]
    call mkrel
    pop eax
    xchg eax, [V_GO]
    push eax
    mov dword [V_OUT], SAVA
    mov dword [V_TURN], 0
    call run
    pop dword [V_GO]
    mov dword [V_OUT], SAVB
.t: inc dword [V_TURN]
    call run
    call cmpst
    cmp dword [V_TURN], 3
    jb .t
.n: inc dword [V_BEF]
    cmp dword [V_BEF], (befe - befs) / 4
    jb near .p
    inc dword [V_FORM]
    mov esi, [V_FP]
    movzx ecx, byte [esi]
    lea esi, [esi + ecx + 1]
    mov [V_FP], esi
    cmp esi, CODEB + formse
    jb near .f
    inc dword [V_PART]

    mov eax, [V_N]
    out DATA_PORT, eax
    mov eax, [V_PART]
    out DATA_PORT, eax
    mov eax, [V_PF]
    out DATA_PORT, eax
    mov eax, [V_DB]
    out DATA_PORT, eax
    mov al, 0x01
    out STATUS_PORT, al
    hlt

; ---- the state of parts 1 to 3 ----
%macro STO 1
    mov [edi], %1
%endmacro
newst:                                  ; new registers, flags, memory, stack
    mov edi, REGS
    call rand
    stosd                               ; EAX
    call rand
    and eax, 3
    add eax, 2
    stosd                               ; ECX: 2 to 5
    call rand
    stosd                               ; EDX
    mov dword [edi], STK - 0x300 + 0x20 ; EBP: into the stack
    mov eax, [V_FORM]                   ; the operand: 64 bytes at one of four places; EDI at +16, ESI at +40
    add eax, [V_PLACE]
    shr eax, 1
    and eax, 3
    movzx eax, word [CODEB + dplace + eax * 2]
    add eax, PAGE1
    mov [V_BLK], eax
    call rand
    and eax, FMASK
    or eax, 2
    mov [V_FL], eax
    mov [V_FLA], eax
    test byte [V_FORM], 3               ; the memory and the stack: new ones for every fourth form
    jz .c
    ret
.c: mov edi, MEMI
    mov ecx, 16
.a: call rand
    stosd
    dec ecx
    jnz .a
    mov edi, STKI                       ; the stack: "back", CS, flags, seven words more
    mov eax, back
    stosd
    mov eax, 8
    stosd
    call rand
    and eax, FMASK
    or eax, 2
    stosd
    mov ecx, 7
.b: call rand
    stosd
    dec ecx
    jnz .b
    ret

jback:                                  ; JMP back at EDI
    mov byte [edi], 0xE9
    mov eax, back + CODEB - 5
    sub eax, edi
    mov [edi + 1], eax
    ret
bytes:                                  ; what stands in front of the branch to EDI (n NOPs behind it: EDX)
    mov eax, [V_BEF]
    mov esi, [CODEB + befs + eax * 4]
    add esi, CODEB
    movzx ecx, byte [esi]
    add esi, 2
    rep movsb
    mov ecx, edx
    mov al, 0x90
    rep stosb
    ret
mkref:                                  ; at CODE2 + 800h: that, three NOPs, an indirect jump to the place
    mov eax, [V_BEF]                    ; (a piece that changes the flags: a JMP instead of a Jcc)
    mov esi, [CODEB + befs + eax * 4]
    cmp byte [CODEB + esi + 1], 0
    je .k
    mov eax, [V_KIND]
    sub eax, 2
    cmp eax, 1
    ja .k
    mov [V_KIND], eax
.k: cmp dword [V_FP], CODEB + formsx    ; (an x87 piece in front of an x87 form: its address would show)
    jb .l
    cmp dword [V_BEF], BEFX
    jne .l
    mov dword [V_BEF], 0
.l: mov edi, CODE2 + 0x800
    mov dword [V_GO], CODE2 + 0x800 - CODEB
    mov edx, 3
    call bytes
    cmp dword [V_KIND], 4
    jb .j
    cmp dword [V_KIND], 5
    ja .j
    je .n
    mov eax, [V_BEF]                    ; CALL: the return address pushed is the real one's
    mov esi, [CODEB + befs + eax * 4]
    movzx eax, byte [CODEB + esi]
    mov edx, [V_P]
    and edx, ~15
    lea eax, [eax + edx - 0x40 - CODEB + 5]
    mov byte [edi], 0x68
    mov [edi + 1], eax
    add edi, 5
    jmp .j
.n: mov byte [edi], 0x8D                ; LOOP: LEA ECX, [ECX - 1]
    mov word [edi + 1], 0xFF49
    add edi, 3
.j: mov word [edi], 0x25FF              ; JMP [V_PO]
    mov dword [edi + 2], V_PO
    ret
mkrel:                                  ; 40h bytes below the place's line: the same piece, the relative branch
    mov edi, [V_P]
    and edi, ~15
    sub edi, 0x40
    lea eax, [edi - CODEB]
    mov [V_GO], eax
    xor edx, edx
    call bytes
    mov eax, [V_KIND]
    mov edx, [V_P]
    sub edx, edi                        ; EDX the distance from here
    jmp [CODEB + kinds + eax * 4]
align 4
kinds   dd kd0, kd1, kd2, kd3, kd4, kd5, kd6
kd0: mov byte [edi], 0xE9
    sub edx, 5
    mov [edi + 1], edx
    ret
kd1: mov byte [edi], 0xEB
    sub edx, 2
    mov [edi + 1], dl
    ret
kd2: call cond
    mov byte [edi], 0x0F
    or al, 0x80
    mov [edi + 1], al
    sub edx, 6
    mov [edi + 2], edx
    ret
kd3: call cond
    or al, 0x70
    mov [edi], al
    sub edx, 2
    mov [edi + 1], dl
    ret
kd4: mov byte [edi], 0xE8
    sub edx, 5
    mov [edi + 1], edx
    mov byte [edi + 5], 0xE9            ; where a RET at the target goes: JMP back
    mov eax, back + CODEB - 10
    sub eax, edi
    mov [edi + 6], eax
    ret
kd5: mov byte [edi], 0xE2
    sub edx, 2
    mov [edi + 1], dl
    ret
kd6: mov byte [edi], 0xE3
    sub edx, 2
    mov [edi + 1], dl
    ret
cond:                                   ; AL: a condition that is true with the flags V_FLA
    push edx
    mov eax, [V_FORM]
    add eax, [V_PLACE]
    xor edx, edx
    mov ecx, 5
    div ecx
    movzx ecx, byte [CODEB + cbit + edx]
    movzx eax, byte [CODEB + ccod + edx]
    bt [V_FLA], ecx
    jc .x
    inc eax
.x: pop edx
    ret
cbit    db 0, 6, 7, 2, 11
ccod    db 2, 4, 8, 10, 0

V_BLK   equ VAR + 0x6C
V_ESPM  equ VAR + 0x84 + 0x20
STKI    equ VAR + 0x300                 ; the stack's ten words
run:                                    ; the code at V_GO with that state; its end to V_OUT
    mov [V_ESPM], esp
    xor eax, eax
    mov [V_TFH], eax
    mov [V_TFH + 4], eax
    mov [V_TFH + 8], eax
    mov [V_TFH + 12], eax
    mov [V_TFH2], eax
    mov edi, [V_BLK]
    mov esi, MEMI
    mov ecx, 16
    rep movsd
    mov edi, STK - 0x300
    mov esi, STKI
    mov ecx, 10
    rep movsd
    cmp dword [V_FP], CODEB + formsx
    jb .a
    fninit
    fld dword [CODEB + xinit]
    fld qword [CODEB + xinit + 4]
.a: cmp dword [V_PART], 2
    jne .b
    mov dword [PTAB + 0x60 * 4], 0x00058006
    mov dword [PTAB + 0x61 * 4], 0x0005B006
    mov eax, cr3
    mov cr3, eax
.b: mov esp, STK - 0x300
    mov edi, [V_BLK]
    add edi, 16
    lea esi, [edi + 24]
    mov ebx, 2
    mov eax, [V_FL]
    cmp dword [V_TFX], 0
    je .c
    or eax, 0x100
.c: push eax
    mov eax, [REGS]
    mov ecx, [REGS + 4]
    mov edx, [REGS + 8]
    mov ebp, [REGS + 12]
    popfd
    jmp [V_GO]
back:                                   ; here it comes back: every register and flag, the handlers' words, the memory
    pushfd
    pushad
    push dword 2
    popfd
    mov esi, esp
    mov edi, [V_OUT]
    mov ecx, 9
    rep movsd
    and dword [edi - 4], FMASK
    mov esi, V_TFH
    mov ecx, 4
    rep movsd
    mov eax, [V_TFH2]
    stosd
    mov esi, [V_BLK]
    mov ecx, 16
    rep movsd
    cmp dword [V_FP], CODEB + formsx
    jb .x
    fnsave [edi]
.x: mov esp, [V_ESPM]
    ret
cmpst:                                  ; SAVA against SAVB
    inc dword [V_N]
    mov esi, SAVA
    mov edi, SAVB
    mov ecx, NST
    cmp dword [V_FP], CODEB + formsx
    jb .a
    add ecx, 27
.a: mov eax, [esi]
    mov edx, [edi]
    add esi, 4
    add edi, 4
    cmp eax, edx
    jne .b
    dec ecx
    jnz .a
    ret
.b: lea ebx, [esi - SAVA - 4]           ; EBX the word's place in the state
    xchg eax, edx

bad:                                    ; EAX found, EDX expected
    push edx
    push eax
    mov eax, [V_PART]
    out DATA_PORT, eax
    mov eax, [V_FORM]
    out DATA_PORT, eax
    mov eax, [V_PLACE]
    out DATA_PORT, eax
    mov eax, [V_KIND]
    out DATA_PORT, eax
    mov eax, [V_BEF]
    out DATA_PORT, eax
    mov eax, [V_TURN]
    out DATA_PORT, eax
    mov eax, ebx
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

part:                                   ; the part's number to port E4
    mov eax, [V_PART]
    out DATA_PORT, eax
    ret
rand:
    imul eax, [V_RND], 1664525
    add eax, 1013904223
    mov [V_RND], eax
    rol eax, 13
    ret
subr:
    mov ebp, [esp]
    ret

; ---- part 4 ----
newline:                                ; line EBX: fifteen instructions of one kind, then RET or one of another kind
    mov edi, ebx
    shr edi, 4
    shl edi, 12
    mov eax, ebx
    and eax, 15
    shl eax, 4
    lea edi, [edi + eax + CODE2 + 0x400]
    call rand
    mov ecx, eax
    and ecx, 7
    mov [KTAB + ebx * 2], cl
    movzx ecx, byte [CODEB + kop + ecx]
    imul ecx, ecx, 0x01010101
    mov [edi], ecx
    mov [edi + 4], ecx
    mov [edi + 8], ecx
    mov [edi + 12], ecx
    mov ecx, 8
    mov edx, ebx
    and edx, 15
    cmp edx, 15                         ; (the last line of the sixteen: always RET)
    je .r
    test eax, 0x300
    jnz .r
    shr eax, 10
    and eax, 7
    mov ecx, eax
.r: mov [KTAB + ebx * 2 + 1], cl
    mov cl, [CODEB + kop + ecx]
    mov [edi + 15], cl
    ret
newtgt:                                 ; branch EBX: JMP, JNZ or CALL and RET, to any byte of any line
    call rand
    shr eax, 7
    and eax, 1023
    mov [LTAB + ebx * 4], eax
    mov edx, eax
    and edx, 0xFF
    and eax, 0x300
    shl eax, 4
    lea edx, [edx + eax + CODE2 + 0x400]        ; EDX its address
    mov edi, ebx
    shl edi, 4
    add edi, CODE2 + 0xE00
    sub edx, edi
    mov eax, ebx
    and eax, 3
    cmp eax, 1
    je .j
    cmp eax, 2
    je .c
    mov byte [edi], 0xE9
    sub edx, 5
    mov [edi + 1], edx
    ret
.j: mov word [edi], 0x850F
    sub edx, 6
    mov [edi + 2], edx
    ret
.c: mov byte [edi], 0xE8
    sub edx, 5
    mov [edi + 1], edx
    mov byte [edi + 5], 0xC3
    ret
step:                                   ; what one byte of kind EDI does
    jmp [CODEB + stept + edi * 4]
s0: inc eax
    ret
s1: dec eax
    ret
s2: inc ecx
    ret
s3: dec ecx
    ret
s4: inc edx
    ret
s5: dec edx
    ret
s6: inc ebp
    ret
s7: dec ebp
    ret
align 4
stept   dd s0, s1, s2, s3, s4, s5, s6, s7
kop     db 0x40, 0x48, 0x41, 0x49, 0x42, 0x4A, 0x45, 0x4D, 0xC3

; ---- part 6 ----
align 4
pexp    dd xa32, xa16, xb32, xb16, xc32, xc16
xa32: add eax, 0x40401111
    ret
xa16: add ax, 0x1111
    inc ax
    inc ax
    ret
xb32: add ax, 0x2222
    inc eax
    inc eax
    ret
xb16: add eax, 0x40402222
    ret
xc32: imul eax, eax, 0x40403333
    ret
xc16: imul ax, ax, 0x3333
    inc ax
    inc ax
    ret
pat     db 0x05, 0x11, 0x11, 0x40, 0x40, 0xCB, 0x90, 0x90, 0x90, 0x90, 0x90, 0x90
        db 0x66, 0x05, 0x22, 0x22, 0x40, 0x40, 0xCB, 0x90, 0x90, 0x90, 0x90, 0x90
        db 0x69, 0xC0, 0x33, 0x33, 0x40, 0x40, 0xCB, 0x90, 0x90, 0x90, 0x90, 0x90
lplace  db 0x05, 0x05, 0x06, 0x06, 0x09, 0x09, 0x0A, 0x0A, 0x04, 0x04
lplacee:

; ---- handlers (data through SS: behind virtual 8086 mode the others are empty) ----
%macro VNE 1                            ; no error code
v%1:
    push dword 0
    push dword %1
    jmp vcom
%endmacro
%macro VER 1
v%1:
    push dword %1
    jmp vcom
%endmacro
    VNE 0
    VNE 3
    VNE 4
    VNE 5
    VNE 6
    VNE 7
    VNE 9
    VNE 16
    VNE 64
    VNE 65
    VER 8
    VER 10
    VER 11
    VER 12
    VER 13
    VER 17
vcom:                                   ; the vector, the error code, EIP, CS, EFLAGS
    push eax
    mov eax, [ss:V_PART]
    cmp al, 7
    je .p7
    cmp al, 9
    je .p9
    cmp al, 10
    je .e
    cmp al, 3
    ja .b
.e: mov eax, [esp + 4]
    mov [ss:V_TFH + 8], eax
    mov eax, [esp + 8]
    mov [ss:V_TFH + 12], eax
    mov eax, [esp + 12]
    sub eax, [ss:V_PO]
    mov [ss:V_TFH2], eax
    mov dword [esp + 12], back          ; go on at "back" with the registers and the flags as they are
    pop eax
    add esp, 8
    iretd
.p7:
    pop eax
    mov edx, [esp + 8]
    jmp p7.g
.p9:
    pop eax
    xor esi, esi
    cmp dword [esp], 6
    jne .u
    inc esi
.u: cmp dword [esp], 64
    je .w
    cmp dword [esp], 6
    je .w
    mov esi, [esp]                      ; (another exception)
.w: push eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    pop eax
    mov esp, [V_ESP]
    jmp p9.r
.b: mov ebx, [esp + 4]                  ; an exception where none is expected: the vector, EIP
    mov eax, [esp + 12]
    mov edx, 0xEEEEEEEE
    jmp bad
v1:
    push eax
    cmp dword [ss:V_PART], 8
    jne .t
    mov eax, [esp + 4]
    mov [ss:V_T], eax
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    pop eax
    iretd
.t: inc dword [ss:V_DB]
    mov eax, [esp + 4]
    sub eax, [ss:V_PO]
    cmp eax, 0x20
    jae .x
    push edx
    mov edx, [ss:V_TFH]
    rol edx, 3
    add edx, eax
    mov [ss:V_TFH], edx
    inc dword [ss:V_TFH + 4]
    pop edx
.x: xor eax, eax
    mov dr6, eax
    pop eax
    iretd
v14:                                    ; the two pages present, then the instruction again
    push eax
    inc dword [ss:V_PF]
    mov eax, cr2
    shr eax, 12
    sub eax, 0x60
    cmp eax, 1
    ja .b
    mov dword [ss:PTAB + 0x60 * 4], 0x00058007
    mov dword [ss:PTAB + 0x61 * 4], 0x0005B007
    mov eax, cr3
    mov cr3, eax
    pop eax
    add esp, 4
    iretd
.b: mov ebx, 14
    mov eax, cr2
    mov edx, [esp + 8]
    jmp bad
V_TFH2  equ VAR + 0x340                 ; the fault's address

; ---- what stands in front of the branch: length, "changes the flags", the bytes ----
%macro BP 2+
    db %%e - %%s, %1
%%s:
    %2
%%e:
%endmacro
%macro BP2 3
    db %%e - %%s, %1
%%s:
    %2
    %3
%%e:
%endmacro
bp0     db 0, 0
bp1:    BP 0, mov eax, [edi]
bp2:    BP 0, mov [edi + 4], edx
bp3:    BP2 0, {push edx}, {pop edx}
bp4:    BP 1, add eax, edx
bp5:    BP 1, add edx, [edi]
bp6:    BP 1, add [edi], eax
bp7:    BP 1, imul eax, edx
bp8:    BP 1, shl edx, 3
bp9:    BP2 0, {lea ecx, [ecx + 1]}, {lea ecx, [ecx - 1]}
bp10:   BP2 0, {fild dword [edi]}, {fistp dword [edi + 8]}
bp11:   BP 0, xchg eax, [edi + 12]
bp12:   BP2 0, {lea esp, [esp - 4]}, {lea esp, [esp + 4]}
bp13:   BP2 0, {pushfd}, {popfd}
bp14:   BP 0, mov edi, edi
bp15:   BP 0, movsd
bp16:   BP2 0, {mov ebp, esp}, {mov [edi], ebp}
NBEF    equ 17
                                        ; part 10's: they make the Jcc's flags
bp17:   BP 0, shl eax, 3
bp18:   BP 0, shr edx, 1
bp19:   BP 0, sar eax, 20
bp20:   BP 0, sar edx, cl
bp21:   BP 0, rol eax, 5
bp22:   BP 0, rcr eax, 1
bp23:   BP 0, shl word [edi], 1
bp24:   BP 0, shr byte [edi + 3], 3
bp25:   BP 0, shld eax, edx, 7
bp26:   BP 0, shrd eax, edx, cl
bp27:   BP 0, shl dh, cl
bp28:   BP 0, sar ax, 4
bp29:   BP 0, rcl dl, 3
bp30:   BP 0, add eax, edx
bp31:   BP 0, add edx, [edi]
bp32:   BP 0, add [edi], eax
bp33:   BP 0, sub ax, dx
bp34:   BP 0, cmp eax, [edi]
bp35:   BP 0, cmp [edi], edx
bp36:   BP 0, cmp byte [edi + 5], 0x33
bp37:   BP 0, test eax, edx
bp38:   BP 0, test byte [edi], 0x40
bp39:   BP 0, inc edx
bp40:   BP 0, dec dword [edi]
bp41:   BP 0, neg eax
bp42:   BP 0, adc dword [edi + 8], 0
bp43:   BP 0, sbb eax, eax
bp44:   BP 0, sbb eax, [edi]
bp45:   BP 0, or eax, eax
bp46:   BP 0, xor ah, dl
bp47:   BP 0, imul eax, edx
bp48:   BP 0, mul dl
bp49:   BP 0, imul eax, [edi], 77
bp50:   BP 0, bt eax, edx
bp51:   BP 0, bts dword [edi], 5
bp52:   BP 0, bsf eax, edx
bp53:   BP 0, stc
bp54:   BP 0, cmc
bp55:   BP 0, cmpxchg [edi], edx
bp56:   BP 0, xadd [edi], eax
bp57:   BP 0, daa
bp58:   BP 0, verr word [V_SEL]
bp59:   BP 0, lar eax, [V_SEL]
bp60:   BP 0, cmpsb
bp61:   BP 0, repe cmpsd
bp62:   BP2 0, {push dword 0xC5}, {popfd}
bp63:   BP2 0, {lahf}, {sahf}
bp64:   BP 0, xor ecx, ecx
bp65:   db bp65e - bp65s, 0
bp65s: fcom dword [edi]
    fnstsw ax
    sahf
bp65e:
NBEFC   equ 64                          ; XOR ECX, ECX
NBEFX   equ 65                          ; the first x87 piece
align 4
befs    dd bp0, bp1, bp2, bp3, bp4, bp5, bp6, bp7, bp8, bp9, bp10, bp11, bp12, bp13, bp14, bp15, bp16
        dd bp17, bp18, bp19, bp20, bp21, bp22, bp23, bp24, bp25, bp26
        dd bp27, bp28, bp29, bp30, bp31, bp32, bp33, bp34, bp35, bp36
        dd bp37, bp38, bp39, bp40, bp41, bp42, bp43, bp44, bp45, bp46
        dd bp47, bp48, bp49, bp50, bp51, bp52, bp53, bp54, bp55, bp56
        dd bp57, bp58, bp59, bp60, bp61, bp62, bp63, bp64, bp65
befe:
BEFX    equ 10
align 4
xinit   dd 1.2345
        dq -9876.54321
cplace  dw 0x200, 0x201, 0x202, 0x203, 0x204, 0x205, 0x206, 0x207, 0x208, 0x209, 0x20A, 0x20B, 0x20C, 0x20D, 0x20E, 0x20F
        dw 0xFF0 + 9, 0xFF0 + 12, 0xFF0 + 14, 0xFF0 + 15
cplacee:
dplace  dw 0x100, 0x10B, 0xFD0, 0xFEE

; ---- part 5: the stores (EDI the place of MOV EAX, imm32; ECX the new constant) ----
%macro ST 1-*
    db %%e - %%s
%%s:
%rep %0
    %1
%rotate 1
%endrep
%%e:
%endmacro
t0: ST {mov [edi + 1], ecx}
t1: ST {mov [edi + 2], cl}
t2: ST {mov word [edi + 3], 0x3344}
t3: ST {xor dword [edi + 1], 0x5A5A00}
t4: ST {mov byte [edi], 0xBA}
t5: ST {xchg esp, edi}, {lea esp, [esp + 5]}, {push ecx}, {xchg esp, edi}
t6: ST {push ecx}, {fild dword [esp]}, {fistp dword [edi + 1]}, {pop ecx}
t7: ST {inc edi}, {mov eax, ecx}, {stosd}
t8: ST {mov al, cl}, {inc edi}, {mov ecx, 4}, {rep stosb}
t9: ST {mov [edi + 4], cl}
align 4
sts     dd t0, t1, t2, t3, t4, t5, t6, t7, t8, t9
stse:

align 4
idtr    dw 66 * 8 - 1
        dd CODEB + idt
gdtr    dw 12 * 8 - 1
        dd CODEB + gdt
align 8
gdt     dq 0
        dw 0xFFFF, 0x0000, 0x9B01, 0x00CF
        dw 0xFFFF, 0x0000, 0x9300, 0x00CF
        dw 0xFFFF, 0x0000, 0x9B01, 0x0000       ; 18h: 16-bit code
        dw 0xFFFF, 0x0000, 0x9300, 0x0000       ; 20h: 16-bit data
        dq 0
        dw 0xFFFF, 0x0000, 0x9B05, 0x0000       ; 30h: CODE2, 16-bit code
        dw 0xFFFF, 0x0000, 0x9B05, 0x0040       ; 38h: CODE2, 32-bit code
        dw 0x0209, 0x0000, 0x9B05, 0x0040       ; 40h: CODE2, 32-bit code, ends at 209h
        dq 0
        dq 0
        dw 0x0067, TSSL, 0x8900, 0x0000         ; 58h: the TSS
%macro GATE 1
        dw v%1, 0x0008, 0xEE00, 0x0000
%endmacro
idt:
        GATE 0
        GATE 1
        dq 0
        GATE 3
        GATE 4
        GATE 5
        GATE 6
        GATE 7
        GATE 8
        GATE 9
        GATE 10
        GATE 11
        GATE 12
        GATE 13
        GATE 14
        dq 0
        GATE 16
        GATE 17
        times 46 dq 0
        GATE 64
        GATE 65

; ---- the forms: the first instruction is the one at the target, what follows uses what it gave ----
%macro F 1-*
    db %%e - %%s
%%s:
%rep %0
    %1
%rotate 1
%endrep
%%e:
%endmacro
%macro SKIP 1                           ; a jump over one instruction
    %1 short %%x
    inc edx
%%x:
%endmacro
%macro CALX 0                           ; a call over two bytes
    call near %%x
    nop
    nop
%%x:
%endmacro
align 4
forms:
    F {nop}
    F {add eax, ecx}
    F {adc edx, eax}, {adc ecx, 0}
    F {sub [edi], eax}, {mov edx, [edi]}
    F {xor ecx, [edi]}
    F {cmp eax, [edi]}, {setc dl}
    F {cmp eax, edx}, {SKIP jb}
    F {test eax, eax}, {SKIP js}
    F {and eax, 0x12345678}
    F {or dword [edi], 0x55}
    F {add byte [edi + 1], 0x7F}
    F {sub ax, cx}
    F {cmp al, 5}, {SKIP jbe}
    F {test byte [edi], 0x40}, {SKIP jz}
    F {test eax, 0x8000}
    F {inc ecx}, {lea edx, [ecx * 4]}
    F {dec dword [edi + 4]}
    F {neg eax}
    F {not dword [edi]}
    F {sbb eax, eax}
    F {adc [edi + 8], edx}
    F {add dword [edi + ebx * 4 + 4], 0x12345678}
    F {mov dword [es:edi + ebx * 8 - 0x10], 0xA1B2C3D4}
    F {mov eax, edx}
    F {mov eax, [edi]}, {add ecx, eax}
    F {mov eax, [edi + 4]}, {mov edx, [eax * 0 + edi]}
    F {mov [edi], edx}, {mov eax, [edi]}
    F {mov dl, [edi + 3]}
    F {mov ah, dl}
    F {mov ax, [edi + 2]}
    F {mov [edi + ecx * 4], edx}
    F {mov eax, [PAGE1 + 0x104]}
    F {mov [PAGE1 + 0x110], al}
    F {mov ecx, 0x89ABCDEF}
    F {mov dh, 0x77}
    F {mov word [edi], 0x1234}
    F {movzx eax, byte [edi + 1]}
    F {movsx ecx, word [edi + 2]}
    F {movzx edx, al}
    F {lea eax, [edi + ecx * 4 + 0x12345678]}
    F {lea eax, [ecx + ecx * 2]}, {mov edx, eax}
    F {lea ax, [bx + si + 4]}
    F {lea esp, [esp + 4]}, {push eax}
    F {mov eax, [word 0x8000]}
    F {mov eax, [ebp + 4]}
    F {mov eax, [esp + 8]}
    F {mov edx, [esp]}
    F {mov [esp - 4], eax}, {mov ecx, [esp - 4]}
    F {mov eax, esp}
    F {xchg eax, ecx}
    F {xchg [edi], edx}
    F {lock add [edi], eax}
    F {lock inc dword [edi]}
    F {cmpxchg [edi], ecx}
    F {xadd [edi], ecx}
    F {bswap eax}
    F {shl eax, 1}
    F {shr edx, cl}, {adc eax, 0}
    F {sar dword [edi], 3}
    F {rol ax, 5}
    F {rcl eax, 1}
    F {rcr edx, cl}
    F {shl eax, 4}, {or eax, ecx}
    F {shld eax, edx, 7}
    F {shrd [edi], eax, cl}
    F {bt eax, ecx}
    F {bts dword [edi], 5}
    F {btc eax, 3}
    F {bsf eax, edx}
    F {bsr ecx, [edi]}
    F {imul eax, ecx}
    F {imul ecx, [edi], -5}
    F {imul edx, eax, 0x12345}
    F {mul ecx}
    F {mul byte [edi]}
    F {cdq}, {idiv ecx}
    F {div ecx}
    F {div byte [edi]}
    F {idiv word [edi]}
    F {cwde}
    F {aam}
    F {aad}
    F {aaa}
    F {das}
    F {xlatb}
    F {push eax}, {pop ecx}
    F {push dword [edi]}, {mov eax, [esp]}
    F {push dword 0x12345678}
    F {push byte 5}, {pop edx}
    F {pop eax}, {mov edx, eax}
    F {pop dword [edi]}
    F {pushad}, {mov eax, [esp + 8]}
    F {popad}
    F {pushfd}, {pop eax}, {and eax, FMASK}
    F {popfd}
    F {push ax}, {pop dx}
    F {enter 8, 0}, {mov [ebp - 4], eax}
    F {enter 4, 1}
    F {leave}
    F {push ds}, {pop es}
    F {pop es}
    F {push ss}, {pop ss}, {inc eax}
    F {add esp, 4}
    F {sub esp, 8}, {mov [esp], eax}
    F {and esp, -16}
    F {push esp}, {pop eax}
    F {ret}
    F {ret 4}
    F {retf}
    F {iretd}
    F {SKIP jz}
    F {SKIP jnc}
    F {SKIP jmp}
    F {jmp near $ + 7}, {inc edx}, {inc edx}
    F {jnz near $ + 8}, {inc edx}, {inc edx}
    F {loop $ + 3}, {inc edx}
    F {jecxz $ + 3}, {inc edx}
    F {loopne $ + 3}, {inc edx}
    F {CALX}
    F {jmp [V_BACK]}
    F {jmp 0x08:back}
    F {jmp far [V_FARC]}
    F {call [V_SUB]}
    F {int 0x41}
    F {int3}
    F {into}
    F {bound eax, [edi]}
    F {clc}
    F {stc}, {adc eax, eax}
    F {cmc}
    F {cld}
    F {std}, {movsd}
    F {cli}
    F {lahf}
    F {sahf}
    F {setnz al}
    F {setl [edi]}
    F {movsb}
    F {movsd}, {mov eax, [edi - 4]}
    F {stosb}
    F {stosd}
    F {lodsd}
    F {lodsb}, {add dl, al}
    F {scasb}
    F {cmpsd}
    F {rep movsd}
    F {rep movsb}
    F {rep stosd}
    F {rep stosb}
    F {repne scasb}
    F {repe cmpsb}
    F {rep lodsb}
    F {mov ax, ds}
    F {mov es, [V_SEL]}, {mov eax, [es:edi]}
    F {mov ss, [V_SEL]}, {inc eax}
    F {mov es, ax}
    F {les eax, [V_FAR]}
    F {lfs edx, [V_FAR]}
    F {sgdt [edi]}
    F {sidt [edi]}
    F {smsw ax}
    F {str ax}
    F {sldt [edi]}
    F {lar eax, ecx}
    F {lsl edx, [V_SEL]}
    F {verr cx}
    F {arpl [edi], dx}
    F {mov eax, cr0}
    F {mov ecx, cr3}
    F {mov eax, dr7}
    F {mov edx, eax}, {mov eax, cr3}, {mov cr3, eax}
    F {clts}
    F {invlpg [edi]}
    F {cpuid}
    F {in al, 0x80}
    F {out 0x80, al}
    F {fs mov eax, [edi]}
    F {db 0x2E, 0x3E, 0x26, 0x64, 0x65, 0x66, 0x8B, 0x07}
    F {db 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x8B, 0x07}
    F {db 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x8B, 0x07}
    F {db 0xF3, 0x90}
    F {db 0xF2, 0x01, 0xC8}
    F {db 0xF0, 0x90}
    F {db 0xF0, 0x01, 0xC8}
    F {db 0x66, 0x66, 0x90}
    F {db 0x0F, 0x0B}
    F {db 0x0F, 0xFF}
    F {db 0x8E, 0xC8}
    F {db 0xC4, 0xC0}
    F {db 0x62, 0xC0}
    F {db 0x8D, 0xC0}
    F {db 0x82, 0xC0, 0x05}
    F {db 0xD6}
formsx:                                 ; the x87: its state is compared too
    F {fwait}
    F {fnop}
    F {fld dword [edi]}
    F {fld qword [edi]}
    F {fld tword [edi]}
    F {fld st1}
    F {fild word [edi]}
    F {fild dword [edi]}
    F {fild qword [edi]}
    F {fbld [edi]}
    F {fst dword [edi]}, {mov eax, [edi]}
    F {fstp dword [edi]}, {mov eax, [edi]}
    F {fst qword [edi + 8]}
    F {fstp qword [edi + 8]}, {fld qword [edi + 8]}
    F {fstp tword [edi]}
    F {fistp dword [edi]}, {mov eax, [edi]}
    F {fist word [edi]}
    F {fistp qword [edi]}
    F {fadd dword [edi]}
    F {fadd st1}
    F {faddp st1}
    F {fmul dword [edi + 4]}
    F {fmul qword [edi]}
    F {fmulp st1}
    F {fsub dword [edi]}
    F {fsubrp st1}
    F {fdiv st1}
    F {fdivr dword [edi]}
    F {fiadd word [edi]}
    F {fimul dword [edi]}
    F {fxch st1}, {fadd st1}
    F {fcom st1}, {fnstsw ax}
    F {fcomp dword [edi]}, {fnstsw ax}, {sahf}
    F {fcompp}, {fnstsw ax}
    F {ftst}, {fnstsw ax}
    F {fxam}, {fnstsw ax}
    F {fabs}
    F {fchs}
    F {fld1}
    F {fldz}, {faddp st1}
    F {fnstsw ax}
    F {fnstsw [edi]}
    F {fnstcw [edi]}, {mov ax, [edi]}
    F {fldcw [CODEB + xcw]}, {fadd st1}
    F {fnclex}
    F {fninit}
    F {ffree st1}
    F {fincstp}
    F {frndint}
    F {fnstenv [edi]}
    F {db 0xD9, 0xD1}
formse:
xcw     dw 0x027F
