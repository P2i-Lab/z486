; p2i_njcc.asm (P2i Lab): near conditional jumps (0F 80-8F).
;
; The Fast core decodes the two opcode bytes of a near Jcc as one opcode, in one clock (njcc,
; decoder.sv). This program checks where every form of them goes:
;   part 1: the 16 conditions on the 32 settings of CF, PF, ZF, SF and OF (rel32);
;   part 2: the 16 conditions right behind a CMP, against SETcc behind the same CMP;
;   part 3: not taken, taken forward, taken backward (a loop), with rel32 and with 66h and rel16, at
;           the 32 alignments of two queue halves, three passes (the first one cold);
;   part 4: behind segment, REP, address-size prefixes, up to nine of them; 200 bytes forward;
;   part 5: LOCK before a relative branch (Jcc, JMP, CALL; near and short): #UD, the saved EIP at
;           the LOCK, and the handler's own code;
;   part 6: an absent page from the second, third... sixth byte of the instruction on: one page
;           fault, at that page, the saved EIP at the first byte; then the jump goes where it must;
;   part 7: the second opcode byte rewritten between two runs;
;   part 8: 16-bit code: rel16, and 66h with rel32, against SETcc.
; Its own loops use short jumps. Port E4: the number of checks; after a failure: the case, the value
; found, the value expected. Status port E0: 01 pass, FF fail.

BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODEB       equ 0x00010000              ; this program's base
PD          equ 0x00000000              ; CR3 = 0
PT1         equ 0x00002000              ; the table of linear 00400000-007FFFFF
L1          equ 0x00400000              ; parts 6 and 7: two code pages
CFR         equ 0x00038000              ; their frames
%define COUNT lea ecx, [ecx + 1]        ; (keeps the flags)

start:
    mov esp, 0x0004F000
    cld
    lgdt [CODEB + gdtr]
    lidt [CODEB + idtr]
    mov dword [CODEB + checks], 0
    mov dword [PD + 4], PT1 + 7
    mov dword [PT1], CFR + 7
    mov dword [PT1 + 4], CFR + 0x1000 + 7
    mov eax, cr3
    mov cr3, eax

; ---------------------------------------------------------------- part 1
    xor ebx, ebx                        ; case: condition * 32 + flags setting
p1_next:
    mov eax, ebx
    and eax, 31
    mov eax, [CODEB + fl_tab + eax * 4]
    mov edx, ebx
    shr edx, 5
    mov edx, [CODEB + c_tab + edx * 4]
    call edx                            ; EAX = 1 if it jumped
    mov ecx, ebx
    shr ecx, 6
    mov edx, [CODEB + m_tab + ecx * 4]  ; the even condition's 32 answers
    mov ecx, ebx
    shr edx, cl
    shr ecx, 5
    xor edx, ecx                        ; an odd one is its opposite
    and edx, 1
    call same
    inc ebx
    cmp ebx, 512
    jb short p1_next

; ---------------------------------------------------------------- part 2
    mov ebx, 1024                       ; case: 1024 + condition * 8 + pair
p2_next:
    mov ecx, ebx
    and ecx, 7
    mov eax, [CODEB + v_tab + ecx * 8]
    mov edx, [CODEB + v_tab + ecx * 8 + 4]
    mov ecx, ebx
    sub ecx, 1024
    shr ecx, 3
    mov ecx, [CODEB + d_tab + ecx * 4]
    call ecx                            ; EAX = 1 if it jumped, EDX = SETcc
    call same
    inc ebx
    cmp ebx, 1024 + 128
    jb short p2_next

; ---------------------------------------------------------------- part 3
    mov ebx, 2000                       ; case: 2000 + pass
    xor ecx, ecx
p3_next:
    call p3_code
    mov eax, ecx
    mov edx, ebx
    sub edx, 1999
    imul edx, edx, 32 * 7
    call same
    inc ebx
    cmp ebx, 2003
    jb short p3_next

; ---------------------------------------------------------------- part 4
    mov ebx, 3000
    xor ecx, ecx
    call p4_code
    mov eax, ecx
    mov edx, P4N * 2 + 2
    call same

; ---------------------------------------------------------------- part 5
%macro LCK 1+                           ; LOCK and a relative branch, ZF set
    mov dword [CODEB + ud_go], %%on
    cmp eax, eax
%%at:
    db 0xF0
    %1
    nop
    nop
%%on:
    mov eax, [CODEB + ud_at]
    mov edx, %%at
    call same
    inc ebx
%endmacro
    mov ebx, 4000
    jmp short p5_go
p5_bad:                                 ; the short forms' target
    jmp near bad
p5_go:
    LCK jz short p5_bad
    LCK jnz short p5_bad                ; (not taken)
    LCK jmp short p5_bad
    LCK jz near bad
    LCK jnz near bad
    LCK jmp near bad
    LCK call bad
    mov eax, [CODEB + ud_n]
    mov edx, 7
    call same

; ---------------------------------------------------------------- part 6
    mov ebp, 1                          ; bytes of the instruction in the first page
p6_next:
    xor edi, edi                        ; EDI = 1: ZF set, it jumps
p6_zf:
    mov ebx, ebp
    shl ebx, 4
    lea ebx, [ebx + edi * 8 + 5000]     ; case: 5000 + 16 * bytes + 8 * ZF + check
    push edi
    mov esi, CODEB + tmpl
    mov edi, CFR + 0x1000
    sub edi, ebp
    mov ecx, tmpl_end - tmpl
    rep movsb
    pop edi
    mov dword [PT1 + 4], CFR + 0x1000 + 6
    mov eax, cr3
    mov cr3, eax
    mov dword [CODEB + pf_n], 0
    mov edx, L1 + 0x1000 - CODEB
    sub edx, ebp
    push edx
    cmp edi, 1
    call edx
    mov edx, edi
    inc edx
    call same                           ; 2: it jumped, 1: it did not
    inc ebx
    mov eax, [CODEB + pf_n]
    mov edx, 1
    call same
    inc ebx
    mov eax, [CODEB + pf_code]
    xor edx, edx
    call same
    inc ebx
    mov eax, [CODEB + pf_cr2]
    mov edx, L1 + 0x1000
    call same
    inc ebx
    mov eax, [CODEB + pf_eip]
    pop edx
    call same
    inc edi
    cmp edi, 2
    jae short .one
    jmp near p6_zf
.one:
    inc ebp
    cmp ebp, 6
    jae short .all
    jmp near p6_next
.all:

; ---------------------------------------------------------------- part 7
    mov ebx, 6000
    mov esi, CODEB + tmpl
    mov edi, CFR + 0x47
    mov ecx, tmpl_end - tmpl
    rep movsb
    mov ebp, L1 + 0x47 - CODEB
p7_next:
    mov eax, ebx
    and eax, 1
    add al, 0x84
    mov [L1 + 0x48], al                 ; JZ for an even case, JNZ for an odd one
    cmp eax, eax
    call ebp
    mov edx, ebx
    and edx, 1
    xor edx, 1
    inc edx
    call same
    inc ebx
    cmp ebx, 6008
    jb short p7_next

; ---------------------------------------------------------------- part 8
    jmp 0x18:c16
p8_back:
    mov ebx, 7000
p8_next:
    movzx eax, byte [CODEB + res16 + ebx - 7000]
    mov edx, eax
    shr edx, 1                          ; bit 1: it jumped; bit 0: SETcc
    and eax, 1
    call same
    inc ebx
    cmp ebx, 7000 + 256
    jb short p8_next

    mov ebx, 9999
    mov eax, [CODEB + checks]
    out DATA_PORT, eax
    cmp eax, 512 + 128 + 3 + 1 + 8 + 50 + 8 + 256
    jne short bad
    mov al, 0x01
    out STATUS_PORT, al
    hlt

; EAX must be EDX (case EBX)
same:
    inc dword [CODEB + checks]
    cmp eax, edx
    je short .ok
    push edx
    push eax
    mov eax, ebx
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
.ok:
    ret

; a jump that went to the wrong side: the case and the count so far
bad:
    mov eax, ebx
    out DATA_PORT, eax
    mov eax, ecx
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

; part 1's routines: EAX = the flags
%macro CND 1
c_ %+ %1:
    push eax
    popfd
    db 0x0F, 0x80 + %1
    dd %%t - ($ + 4)
    xor eax, eax
    ret
    nop
%%t:
    mov eax, 1
    ret
%endmacro
; part 2's: CMP EAX, EDX
%macro CMPC 1
d_ %+ %1:
    cmp eax, edx
    db 0x0F, 0x90 + %1, 0xC1            ; SETcc CL
    cmp eax, edx
    db 0x0F, 0x80 + %1
    dd %%t - ($ + 4)
    xor eax, eax
    movzx edx, cl
    ret
%%t:
    movzx edx, cl
    mov eax, 1
    ret
%endmacro
%assign n 0
%rep 16
    CND n
%assign n n + 1
%endrep
%assign n 0
%rep 16
    CMPC n
%assign n n + 1
%endrep

; part 3: 7 counts a block
%macro BLOCK 1
    align 32
    times %1 nop
    cmp eax, eax
    jnz near bad                        ; not taken
    COUNT
    jz near %%a                         ; taken, forward
    jmp near bad
%%a:
    COUNT
    mov esi, 3
%%b:
    COUNT
    dec esi
    jnz near %%b                        ; taken twice, backward
    cmp eax, eax
    db 0x66, 0x0F, 0x84
    dw %%c - ($ + 2)
    jmp near bad
%%c:
    COUNT
    db 0x66, 0x0F, 0x85
    dw bad - ($ + 2)
    COUNT
%endmacro
p3_code:
%assign n 0
%rep 32
    BLOCK n
%assign n n + 1
%endrep
    ret

; part 4: 2 counts a form
%assign P4_FORMS 0
%macro PRE 1+                           ; rel32
    cmp eax, eax
    db %1
    db 0x0F, 0x84
    dd %%a - ($ + 4)
    jmp near bad
%%a:
    COUNT
    db %1
    db 0x0F, 0x85
    dd bad - ($ + 4)
    COUNT
%assign P4_FORMS P4_FORMS + 1
%endmacro
%macro PRE16 1+                         ; with 66h: rel16
    cmp eax, eax
    db %1
    db 0x0F, 0x84
    dw %%a - ($ + 2)
    jmp near bad
%%a:
    COUNT
    db %1
    db 0x0F, 0x85
    dw bad - ($ + 2)
    COUNT
%assign P4_FORMS P4_FORMS + 1
%endmacro
p4_code:
    PRE 0x2E
    PRE 0x3E
    PRE 0x26
    PRE 0x36
    PRE 0x64
    PRE 0x65
    PRE 0xF2
    PRE 0xF3
    PRE 0x67
    PRE 0x67, 0xF3, 0x3E
    PRE 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x2E, 0x3E
    PRE16 0x66
    PRE16 0x66, 0x66
    PRE16 0x2E, 0x66
    PRE16 0x66, 0x3E, 0xF2
    PRE16 0x67, 0x66, 0x64, 0xF3
    cmp eax, eax                        ; forward over 200 bytes: bit 7 of the displacement set
    jz near .f1
    jmp near bad
    times 195 nop
.f1:
    COUNT
    db 0x66, 0x0F, 0x84
    dw .f2 - ($ + 2)
    jmp near bad
    times 195 nop
.f2:
    COUNT
    ret
P4N equ P4_FORMS

; parts 6 and 7: copied
tmpl:
    db 0x0F, 0x84
    dd .t - ($ + 4)
    mov eax, 1
    ret
    nop
.t:
    mov eax, 2
    ret
tmpl_end:

; #UD: note the EIP, go on at ud_go
ud:
    push eax
    inc dword [CODEB + ud_n]
    mov eax, [esp + 4]
    mov [CODEB + ud_at], eax
    mov eax, [CODEB + ud_go]
    mov [esp + 4], eax
    pop eax
    iretd

; page fault: note what it says, map part 6's second page, run the instruction again
pf:
    push eax
    inc dword [CODEB + pf_n]
    mov eax, [esp + 4]
    mov [CODEB + pf_code], eax
    mov eax, [esp + 8]
    mov [CODEB + pf_eip], eax
    mov eax, cr2
    mov [CODEB + pf_cr2], eax
    mov dword [PT1 + 4], CFR + 0x1000 + 7
    mov eax, cr3
    mov cr3, eax
    pop eax
    add esp, 4
    iretd

; ---------------------------------------------------------------- part 8, 16-bit code
BITS 16
c16:
    xor ebx, ebx                        ; condition * 8 + pair, then the same with 66h (bit 7)
.next:
    mov ecx, ebx
    and ecx, 7
    mov eax, [dword CODEB + v_tab + ecx * 8]
    mov edx, [dword CODEB + v_tab + ecx * 8 + 4]
    mov ecx, ebx
    shr ecx, 3
    mov ecx, [dword CODEB + e_tab + ecx * 4]
    call cx
    mov [dword CODEB + res16 + ebx], al
    inc ebx
    cmp ebx, 256
    jb short .next
    jmp dword 0x08:p8_back
%macro C16 2                            ; condition, 66h or not
e_ %+ %1 %+ _ %+ %2:
    cmp eax, edx
    db 0x0F, 0x90 + %1, 0xC1            ; SETcc CL
    cmp eax, edx
%if %2
    db 0x66, 0x0F, 0x80 + %1
    dd %%t - ($ + 4)
%else
    db 0x0F, 0x80 + %1
    dw %%t - ($ + 2)
%endif
    mov al, cl
    ret
%%t:
    mov al, cl
    or al, 2
    ret
%endmacro
%assign n 0
%rep 16
    C16 n, 0
    C16 n, 1
%assign n n + 1
%endrep
BITS 32

align 4
c_tab:
%assign n 0
%rep 16
    dd c_ %+ n
%assign n n + 1
%endrep
d_tab:
%assign n 0
%rep 16
    dd d_ %+ n
%assign n n + 1
%endrep
e_tab:
%assign n 0
%rep 16
    dd e_ %+ n %+ _0
%assign n n + 1
%endrep
%assign n 0
%rep 16
    dd e_ %+ n %+ _1
%assign n n + 1
%endrep
; the flags words of part 1: CF, PF, ZF, SF, OF are bits 0-4 of the setting
fl_tab:
%assign f 0
%rep 32
    dd 2 + (f & 1) * 0x001 + ((f >> 1) & 1) * 0x004 + ((f >> 2) & 1) * 0x040 + ((f >> 3) & 1) * 0x080 + ((f >> 4) & 1) * 0x800
%assign f f + 1
%endrep
; the answers of O, B, Z, BE, S, P, L, LE: bit f for the setting f
%macro MASK 1
%assign m 0
%assign f 0
%rep 32
%assign fc f & 1
%assign fp (f >> 1) & 1
%assign fz (f >> 2) & 1
%assign fs (f >> 3) & 1
%assign fo (f >> 4) & 1
%assign m m | ((%1) << f)
%assign f f + 1
%endrep
    dd m
%undef fc                               ; (the next call's parameter keeps its names)
%undef fp
%undef fz
%undef fs
%undef fo
%endmacro
m_tab:
    MASK fo
    MASK fc
    MASK fz
    MASK fc | fz
    MASK fs
    MASK fp
    MASK fs ^ fo
    MASK fz | (fs ^ fo)
; pairs compared in parts 2 and 8
v_tab:
    dd 0, 0,  1, 0,  0, 1,  0x80000000, 1,  0x7FFFFFFF, 0xFFFFFFFF,  5, 0x80000005,  0xFF, 0x7F,  0x80000003, 0x80000003
checks   dd 0
ud_n     dd 0
ud_at    dd 0
ud_go    dd 0
pf_n     dd 0
pf_code  dd 0
pf_cr2   dd 0
pf_eip   dd 0
res16    times 256 db 0
idtr     dw 15 * 8 - 1
         dd CODEB + idt
gdtr     dw 4 * 8 - 1
         dd CODEB + gdt
align 8
gdt:     dq 0
         dw 0xFFFF, 0x0000, 0x9A01, 0x00CF       ; 08: code, base CODEB, 32-bit
         dw 0xFFFF, 0x0000, 0x9200, 0x00CF       ; 10: data, flat
         dw 0xFFFF, 0x0000, 0x9A01, 0x0000       ; 18: code, base CODEB, 16-bit
idt:     times 6 dq 0
         dw ud, 0x0008, 0x8E00, 0
         times 7 dq 0
         dw pf, 0x0008, 0x8E00, 0
