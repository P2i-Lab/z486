; p2i_ret.asm (P2i Lab, 2026-12-16): near RET. The Fast core sends the fetch to the target that its return stack predicts in
; the clock where the return address is still being read (ret1: z486.sv), and once more if the prediction was not right.
;   1 calls of seven kinds (near; RET 8; 16-bit operand; through a register; seven in each other: the return stack holds four;
;     a routine that changes its return address; PUSH and RET without a call), with 19 kinds of instructions in front of the RET
;     and 25 behind the return: every register (ESP too), the flags and 80 bytes of memory against the same sequence with three
;     NOPs behind each instruction
;   2 the same on a 16-bit stack
;   3 the same with the operand's page absent (#PF once, then the instruction again)
;   4 the same under the trap flag
;   5 the code at the return changed just before the RET, 0 to 6 NOPs away, by seven kinds of stores, at 16 places in its line
;   6 a return to the first byte of an absent page, and to an instruction that runs into one
;   7 a return beyond the code segment's limit, predicted or not
; Port E4: each part's number as it begins; part 7's faults; at the end the number of checks, 8, the number of #PF, of traps
; and of #GP; after a failure: the part, the case, the place, the word found, the one expected. Status port E0: 01 pass, FF
; fail. +p2i_ret1_off must give the same words; +p2i_ret1_break=1 must fail.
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
V_CASE  equ VAR + 0x14
V_FL    equ VAR + 0x18                  ; the flags before the sequence
V_EDI   equ VAR + 0x1C
V_GP    equ VAR + 0x20
V_RET   equ VAR + 0x2C
REGS    equ VAR + 0x40                  ; what the sequence begins with: EAX ECX EDX EBP ESI
SAVA    equ VAR + 0x80                  ; the state behind the sequence with NOPs: PUSHAD, PUSHFD, then 80 bytes of memory
SAVB    equ VAR + 0x100                 ; and without
MEMI    equ VAR + 0x180                 ; the memory before: 80 bytes
PAGE1   equ 0x00060000                  ; two pages (frames 58h and 5Bh)
CODE2   equ 0x00050000                  ; code written by the program
FMASK   equ 0x08D5
STK     equ 0x0000F000                  ; the stack: below 64 KB, the same for a 32-bit and a 16-bit SS

start:
    mov esp, STK
    cld
    lgdt [CODEB + gdtr]
    lidt [CODEB + idtr]
    mov edi, VAR
    mov ecx, 0x100
    xor eax, eax
    rep stosd
    mov dword [V_RND], 0x3456789
    mov dword [PTAB + 0x60 * 4], 0x00058007
    mov dword [PTAB + 0x61 * 4], 0x0005B007
    mov eax, cr3
    mov cr3, eax
    inc dword [V_PART]
    jmp p1

; ---- 1 to 4 ----
%macro GAP 0
%if GAPS
    nop
    nop
    nop
%endif
%endmacro
%macro CALR 0-1+ inc eax                  ; a call; the routine: one instruction, RET
    jmp short %%c
%%s:
    %1
    GAP
    ret
%%c:
    call %%s
%endmacro
%macro CALI 0-1+ inc eax                  ; RET 8
    push eax
    push edx
    jmp short %%c
%%s:
    %1
    GAP
    ret 8
%%c:
    call %%s
%endmacro
%macro CAL16 0-1+ inc eax                ; a 16-bit return address
    jmp short %%c
%%s:
    %1
    GAP
    o16 ret
%%c:
    call word %%s
%endmacro
%macro CALE 0-1+ inc eax                  ; a call through a register
    jmp short %%c
%%s:
    %1
    GAP
    ret
%%c:
    mov esi, %%s
    call esi
%endmacro
%macro CALN 0-1+ inc eax                  ; seven routines in each other
    jmp short %%c
%%s:
    dec ecx
    jz short %%e
    call %%s
    GAP
    %1
    GAP
%%e:
    ret
%%c:
    mov ecx, 7
    call %%s
%endmacro
%macro CALW 0-1+ inc eax                  ; the routine changes its return address
    jmp short %%c
%%s:
    mov dword [esp], %%t
    %1
    GAP
    ret
%%c:
    call %%s
    GAP
    add ebp, 0x11111111
%%t:
%endmacro
%macro CALP 0-1+ inc eax                  ; RET without a call
    push dword %%t
    %1
    GAP
    ret
    add ebp, 0x11111111
%%t:
%endmacro
%macro OUTR 0-1+ inc eax                  ; the same around another call
    jmp near %%c
%%s:
    %1
    GAP
    ret
%%c:
    call %%s
%endmacro
%macro OUTN 0-1+ inc eax                  ; the same around another call
    jmp near %%c
%%s:
    dec ecx
    jz near %%e
    call %%s
    GAP
    %1
    GAP
%%e:
    ret
%%c:
    mov ecx, 7
    call %%s
%endmacro
%macro OUTW 0-1+ inc eax                  ; the same around another call
    jmp near %%c
%%s:
    mov dword [esp], %%t
    %1
    GAP
    ret
%%c:
    call %%s
    GAP
    add ebp, 0x11111111
%%t:
%endmacro
%macro OUTP 0-1+ inc eax                  ; the same around another call
    push dword %%t
    %1
    GAP
    ret
    add ebp, 0x11111111
%%t:
%endmacro
%macro NN 0                             ; nothing
%endmacro
%macro PP 0                             ; the return address popped and pushed again
    pop esi
    push esi
%endmacro
%macro PX 0                             ; a register kept on the stack
    push ecx
    mov ecx, edx
    pop ecx
%endmacro
%macro EN 0                             ; a frame
    push ebp
    mov ebp, esp
    sub esp, 8
    mov [ebp - 4], eax
    mov edx, [ebp - 4]
    leave
%endmacro
%macro EL 0
    enter 8, 0
    mov [ebp - 8], edx
    leave
%endmacro
%macro X8 0                             ; an x87 store in front
    fild dword [edi]
    fistp dword [edi + 8]
%endmacro
%macro X8L 0
    fild dword [edi + 4]
    fistp qword [edi + 16]
    mov ecx, [edi + 16]
%endmacro
%macro JF 0-1 jz                        ; a conditional jump over one instruction
    %1 short %%x
    inc edx
%%x:
%endmacro
%macro LF 0                             ; a LOOP over one instruction
    loop %%x
    inc edx
%%x:
%endmacro
%macro RM 0                             ; a short string copy
    mov esi, MEMI
    mov ecx, 2
    rep movsb
%endmacro
%macro SG 0                             ; a segment register
    mov ax, ds
    mov es, ax
%endmacro
%macro JN 0
    jmp near %%x
    inc edx
%%x:
%endmacro
%macro SEQ 1-*                          ; a sequence, first with NOPs, then as it is
    call set2
    push dword [V_FL]
    popfd
%assign GAPS 1
%rep %0
    %1
    GAP
%rotate 1
%endrep
    mov esi, 0                          ; (ESI holds addresses of this code)
    pushfd
    pushad
    mov edi, SAVA
    call get2
    call set2
    call set3
    push dword [V_FL]
    popfd
%assign GAPS 0
%rep %0
    %1
%rotate 1
%endrep
    mov esi, 0                          ; (ESI holds addresses of this code)
    pushfd
    pushad
    mov edi, SAVB
    call get2
    call chk2
%endmacro
%macro KIND 1                           ; one kind of call: what stands in front of the RET, what follows the return
    SEQ {%1 {NN}}, {mov ebp, eax}
    SEQ {%1 {mov eax, [edi]}}, {mov ebp, eax}
    SEQ {%1 {mov [edi + 4], edx}}, {mov ebp, [edi + 4]}
    SEQ {%1 {add edx, [edi]}}, {JF jc}
    SEQ {%1 {add [edi], edx}}, {add ebp, [edi]}
    SEQ {%1 {cmp eax, edx}}, {JF jz}, {JF jc}
    SEQ {%1 {test byte [edi], 1}}, {JF jnz}
    SEQ {%1 {PP}}, {inc ecx}
    SEQ {%1 {PX}}, {lea ecx, [eax * 4 + edx]}
    SEQ {%1 {imul eax, edx}}, {mov [edi + 4], eax}
    SEQ {%1 {shl edx, 3}}, {adc eax, 0}
    SEQ {%1 {X8}}, {mov eax, [edi + 8]}
    SEQ {%1 {X8L}}, {add eax, ecx}
    SEQ {%1 {JF}}, {JF jnz}
    SEQ {%1 {LF}}, {LF}
    SEQ {%1 {EN}}, {add eax, edx}
    SEQ {%1 {EL}}, {mov eax, [edi]}
    SEQ {%1 {RM}}, {mov eax, edi}
    SEQ {%1 {SG}}, {mov ecx, [es:edi]}
    SEQ {%1}, {mov [edi + 4], eax}, {mov ebp, [edi + 4]}
    SEQ {%1}, {add [edi], eax}
    SEQ {%1}, {push eax}, {pop ecx}
    SEQ {%1}, {X8}, {mov eax, [edi + 8]}
    SEQ {%1}, {movzx ecx, byte [edi + 3]}
    SEQ {%1}, {xchg eax, [edi]}
    SEQ {%1}, {RM}
    SEQ {%1}, {JN}, {inc ecx}
    SEQ {%1}, {sbb ecx, ecx}
    SEQ {%1}, {OUTR {mov eax, [edi]}}, {mov ebp, eax}
    SEQ {%1}, {OUTP}, {%1}, {mov ebp, eax}
    SEQ {%1}, {%1}, {%1}, {%1}, {%1}, {add ebp, eax}
    SEQ {OUTR {%1}}, {OUTW {%1}}, {OUTR}, {mov [edi + 4], eax}
    SEQ {OUTP {%1}}, {OUTN {%1}}, {mov [edi + 4], eax}
%endmacro
p1: call part
    xor ebx, ebx                        ; BL the place
.l: mov eax, [V_PART]                   ; part 2: SS with a 16-bit stack pointer
    cmp al, 2
    mov ax, 0x10
    jne .s
    mov ax, 0x28
.s: mov ss, ax
    mov esp, STK
    movzx eax, bl
    movzx edi, word [CODEB + places + eax * 2]
    add edi, PAGE1
    mov [V_EDI], edi
    mov edi, REGS                       ; the registers and the memory
    mov ecx, 5
.r: call rand
    stosd
    dec ecx
    jnz .r
    and dword [REGS + 4], 3
    inc dword [REGS + 4]
    mov edi, MEMI
    mov ecx, 20
.u: call rand
    stosd
    dec ecx
    jnz .u
    call rand
    and eax, FMASK
    or eax, 2
    mov [V_FL], eax
    mov dword [V_CASE], 0
    KIND CALR
    KIND CALI
    KIND CAL16
    KIND CALE
    KIND CALN
    KIND CALW
    KIND CALP
    inc bl
    cmp dword [V_PART], 1
    je .k
    inc bl
.k: cmp bl, (placee - places) / 2
    jb near .l
    mov ax, 0x10
    mov ss, ax
    mov esp, STK
    inc dword [V_PART]
    cmp dword [V_PART], 5
    jb near p1

; ---- 5 ----
    call part
    xor ebx, ebx                        ; BL the place, BH the kind of store, EBX 23:16 the NOPs
    mov dword [V_CASE], 0
.a: movzx edi, bl
    add edi, CODE2 + 0x100              ; CALL ESI; MOV EAX, imm32; RET
    mov ebp, edi
    mov dword [edi], 0x1111B8D6         ; (the first byte: below)
    mov byte [edi + 0], 0xFF
    mov byte [edi + 1], 0xD6
    mov byte [edi + 2], 0xB8
    mov dword [edi + 3], 0x11111111
    mov byte [edi + 7], 0xC3
    sub ebp, CODEB
    mov edx, 3                          ; its lines are kept: three times with a routine that only returns
.b: mov esi, rnone
    call ebp
    dec edx
    jnz .b
    push eax
    movzx eax, bh                       ; the routine: [stores + 4 * kind], into it 0 to 6 NOPs away from its RET
    mov esi, [CODEB + stores + eax * 4]
    mov eax, ebx
    shr eax, 16
    mov esi, [CODEB + esi + eax * 4]
    pop eax
    add edi, 3                          ; EDI the immediate
    call rand
    mov ecx, eax
    call ebp
    mov edx, [edi]                      ; EAX what the instruction gave, EDX what is in memory
    inc dword [V_N]
    cmp eax, edx
    jne near bad
    cmp eax, 0x11111111
    je near bad
    inc dword [V_CASE]
    add ebx, 0x10000
    cmp ebx, 0x70000
    jb near .a
    and ebx, 0xFFFF
    inc bh
    cmp bh, (storese - stores) / 4
    jb near .a
    mov bh, 0
    inc bl
    cmp bl, 16
    jb near .a
    inc dword [V_PART]

; ---- 6 ----
    call part
    xor ebx, ebx                        ; the return address: 51000h - BL
.c: mov edi, CODE2 + 0x1000 - 2
    sub edi, ebx
    mov ebp, edi
    mov word [edi], 0xD6FF              ; CALL ESI; MOV EAX, imm32; INC EAX; RET
    mov byte [edi + 2], 0xB8
    mov dword [edi + 3], 0x12345677
    mov word [edi + 7], 0xC340
    sub ebp, CODEB
    mov edx, 2
.d: mov esi, rnone
    call ebp
    dec edx
    jnz .d
    mov esi, rpage
    xor eax, eax
    call ebp
    inc dword [V_N]
    mov edx, 0x12345678
    cmp eax, edx
    jne near bad
    inc ebx
    cmp ebx, 7
    jb .c
    inc dword [V_PART]

; ---- 7 ----
    call part
    xor ebx, ebx
.e: mov eax, [CODEB + lcase + ebx * 4]
    push dword 0x2
    popfd
    mov ecx, 0x77
    mov [V_EDI], esp
    push dword 0x20
    push eax
    mov eax, [CODEB + larg + ebx * 4]
    push eax
    mov eax, 0x55
    jmp far [CODEB + lfar + ebx * 8]
p7r:                                    ; the handler: the saved EIP, ECX
    out DATA_PORT, eax
    mov eax, ecx
    out DATA_PORT, eax
    inc ebx
    cmp ebx, (lcasee - lcase) / 4
    jb near p1.e7
    inc dword [V_PART]
    mov eax, [V_N]
    out DATA_PORT, eax
    mov eax, [V_PART]
    out DATA_PORT, eax
    mov eax, [V_PF]
    out DATA_PORT, eax
    mov eax, [V_DB]
    out DATA_PORT, eax
    mov eax, [V_GP]
    out DATA_PORT, eax
    mov al, 0x01
    out STATUS_PORT, al
    hlt
p1.e7:
    jmp near p1.e

rnone:
    ret
rpage:                                  ; the page at the return taken away (or the one that the instruction runs into)
    mov dword [PTAB + 0x51 * 4], 0x00051006
    push eax
    mov eax, cr3
    mov cr3, eax
    pop eax
    ret
%macro STORES 1+                        ; a routine with the store, then 0 to 6 NOPs
%assign K 0
%rep 7
%%r %+ K:
    %1
    times K nop
    ret
%assign K K + 1
%endrep
align 4
%%t:
%assign K 0
%rep 7
    dd %%r %+ K
%assign K K + 1
%endrep
%xdefine LASTT %%t
%endmacro
    STORES mov [edi], ecx
%xdefine T0 LASTT
    STORES mov [edi + 1], cl
%xdefine T1 LASTT
    STORES mov word [edi + 2], 0x3344
%xdefine T2 LASTT
    STORES xor dword [edi], 0x5A5A00
%xdefine T3 LASTT
    STORES mov byte [edi], 0x77
%xdefine T4 LASTT
%macro PU 0
    xchg esp, edi
    add esp, 4
    push ecx
    xchg esp, edi
%endmacro
    STORES PU
%xdefine T5 LASTT
%macro FS 0
    push ecx
    fild dword [esp]
    fistp dword [edi]
    pop ecx
%endmacro
    STORES FS
%xdefine T6 LASTT
align 4
stores  dd T0, T1, T2, T3, T4, T5, T6
storese:
lcase   dd 0, 0, 0, 0
lcasee:
larg    dd 0x40, 0x20, 0x1F, 0x10
lfar    dd 0x00                         ; RET at 00h to 40h, 20h; a call at the segment's end whose RET returns to 20h; RET to 10h, which is inside: RETs again to 20h
        dw 0x20, 0
        dd 0x00
        dw 0x20, 0
        dd 0x1B
        dw 0x20, 0
        dd 0x00
        dw 0x20, 0
align 32
lseg:                                   ; the short code segment (limit 1Fh)
    ret                                 ; 00h: to the word on the stack
    times 0x0F nop
    inc ecx                             ; 10h
    ret
    times 0x09 nop
    db 0xE8, 0xF0, 0xFF, 0xFF, 0xFF     ; 1Bh: CALL 10h; the next address is 20h
    times 0x20 nop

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

set2:                                   ; the memory and the registers (EBX stays)
    mov edi, [V_EDI]
    mov esi, MEMI
    mov ecx, 20
    rep movsd
    mov edi, [V_EDI]
    mov eax, [REGS]
    mov ecx, [REGS + 4]
    mov edx, [REGS + 8]
    mov ebp, [REGS + 12]
    mov esi, [REGS + 16]
    ret
set3:                                   ; before the sequence without NOPs: the operand's page absent, or TF
    push eax
    mov eax, [V_PART]
    cmp al, 3
    jb .x
    ja .t
    mov dword [PTAB + 0x60 * 4], 0x00058006
    mov dword [PTAB + 0x61 * 4], 0x0005B006
    mov eax, cr3
    mov cr3, eax
    jmp .x
.t: or dword [V_FL], 0x100
.x: pop eax
    ret
get2:                                   ; the state on the stack (PUSHAD, PUSHFD) and the memory, to EDI
    and dword [V_FL], ~0x100
    push dword 2
    popfd                               ; (TF off)
    pop dword [V_RET]
    mov ecx, 9
.a: pop eax
    stosd
    dec ecx
    jnz .a
    and dword [edi - 4], FMASK
    mov esi, [V_EDI]
    mov ecx, 20
    rep movsd
    mov esp, STK
    jmp [V_RET]
chk2:
    inc dword [V_N]
    inc dword [V_CASE]
    mov esi, SAVA
    mov edi, SAVB
    mov ecx, 29
    repe cmpsd
    jne .b
    ret
.b: mov edx, [esi - 4]
    mov eax, [edi - 4]

bad:                                    ; EAX found, EDX expected
    push edx
    push eax
    mov eax, [V_PART]
    out DATA_PORT, eax
    mov eax, [V_CASE]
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

vdb:
    inc dword [V_DB]
    push eax
    xor eax, eax
    mov dr6, eax
    pop eax
    iretd
vgp:                                    ; part 7 only: the saved EIP
    inc dword [V_GP]
    pop eax
    cmp eax, 0
    jne bad
    pop eax
    mov esp, [V_EDI]
    jmp dword p7r
vpf:                                    ; the pages present, then the instruction again
    push eax
    inc dword [V_PF]
    mov eax, cr2
    shr eax, 12
    cmp eax, 0x60
    je .k
    cmp eax, 0x61
    je .k
    mov edx, 0x51
    cmp eax, edx
    jne near bad
.k:
    mov dword [PTAB + 0x60 * 4], 0x00058007
    mov dword [PTAB + 0x61 * 4], 0x0005B007
    mov dword [PTAB + 0x51 * 4], 0x00051007
    mov eax, cr3
    mov cr3, eax
    pop eax
    add esp, 4
    iretd

align 4
places  dw 0x100, 0x10A, 0xFFE, 0xFF0
placee:
align 4
idtr    dw 15 * 8 - 1
        dd CODEB + idt
gdtr    dw 6 * 8 - 1
        dd CODEB + gdt
align 8
gdt     dq 0
        dw 0xFFFF, 0x0000, 0x9B01, 0x00CF
        dw 0xFFFF, 0x0000, 0x9300, 0x00CF
        dw 0xFFFF, 0x0000, 0x9B01, 0x0000       ; 18h: 16-bit code
        dw 0x001F, lseg, 0x9B01, 0x0040         ; 20h: 32 bytes of 32-bit code
        dw 0xFFFF, 0x0000, 0x9300, 0x0000       ; 28h: a 16-bit stack
idt     dq 0
        dw vdb, 0x0008, 0x8E00, 0x0000
        times 11 dq 0
        dw vgp, 0x0008, 0x8E00, 0x0000
        dw vpf, 0x0008, 0x8E00, 0x0000
