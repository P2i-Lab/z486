; p2i_dtcmode.asm (P2i Lab, 2026-12-24): the same bytes run in four modes: 16-bit and 32-bit protected mode, virtual 8086 mode, real mode. The Fast core
; keeps the first instruction at the target of a relative branch decoded, with its mode (CS.D, CR0.PE and not EFLAGS.VM: decoder.sv, DECODED TARGETS,
; dtcmode); one that was kept in another mode must not be taken. The modes follow each other by far JMP, CALL, RET, IRET, INT, MOV CR0 and LMSW, and each
; change goes straight to a relative branch into the body below, which ran in the mode before: no branch can come earlier behind a change. The entries of
; another mode differ in CS.D alone (16 and 32 bits), in PE alone (16 bits and V86) or in both (32 bits and V86); a write to CR0 ends every kept line.
; Port E4: the number of runs; after a failure the run, EAX, the value expected. Status port E0: 01 pass, FF fail. On the Fast core
; each +p2i_dtcmode_break=1 to 4 and +p2i_dtc_break=3 must fail. Passes on both cores.
BITS 16
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODEB   equ 0x00010000                  ; linear address of offset 0 (real and V86 mode: CS = 1000h)
STACK0  equ 0x7000
STACK3  equ 0x6800                      ; in V86 mode
VAL     equ 0x5000                      ; a byte of the data for ES = 0; for ES = 10h in real and V86 mode the one 100h behind it
RUN     equ 0x6000                      ; the number of the run
WANT    equ 0x6004                      ; what it must give
CR_R    equ 0x6008                      ; CR0 without PE
CR_P    equ 0x600C                      ;   and with it
LEFT    equ 0x6010
TURNS   equ 3                           ; the lines come in for the new level; the instructions are kept anew; they are taken
LOOPS   equ 4
; EAX behind three turns of the body, from 0
X_REAL  equ 0xC0C0CCF2
X_V86   equ 0xC0C0CCF2
X_16    equ 0xC0C0CC4D
X_32    equ 0x8180CC47

start:
    jmp near begin

align 8
gdt:
    dq 0
    dw 0xFFFF, 0x0000, 0x9B01, 0x0040   ; 08h: 32-bit code, base 10000h
    dw 0xFFFF, 0x0000, 0x9300, 0x00CF   ; 10h: data, base 0
    dw 0xFFFF, 0x0000, 0x9B01, 0x0000   ; 18h: 16-bit code, base 10000h
    dw tss_end - tss - 1, tss, 0x8901, 0x0000   ; 20h: the TSS
    dw 0xFFFF, 0x0000, 0x9300, 0x0000   ; 28h: 16-bit stack, base 0
gdtr:
    dw gdtr - gdt - 1
    dd CODEB + gdt
idtr:
    dw 0x44 * 8 - 1
    dd CODEB + idt
align 4
tss:
    dd 0, STACK0, 0x28
    times 22 dd 0
    dw 0, 0x68
    times 33 db 0                       ; the ports up to FFh are open (V86 mode)
    db 0xFF
tss_end:
align 8
idt:
    times 0x40 dq 0
    dw body, 0x0008, 0x8E00, 0          ; INT 40h: 32-bit code
    dw body, 0x0018, 0x8E00, 0          ; INT 41h: 16-bit code
    dw body, 0x0008, 0xEE00, 0          ; INT 42h, 43h: the same from V86 mode
    dw body, 0x0018, 0xEE00, 0

; the body: bytes that mean something in each mode. Its first instruction, where a change of the mode leads to, is a relative branch itself (behind MOV CR0
; and LMSW the branch to body_a stands in the program)
align 16, db 0x90
body:
    db 0xEB, body_a - $ - 2             ; jmp short body_a
align 16, db 0x90
body_a:
    db 0x05, 0x11, 0x22, 0x40, 0x40     ; 32 bits: add eax, 40402211h; 16 bits: add ax, 2211h / inc ax / inc ax
    db 0xEB, body_b - $ - 2
align 16, db 0x90
    times 13 db 0x90
body_b:                                 ; 32 bits: it goes on in the next line; 16 bits: it ends with this one
    db 0xBE, 0x03, 0x00, 0x40, 0x40     ; mov esi, 40400003h; mov si, 3 / inc ax / inc ax
    db 0x01, 0xF0                       ; add eax, esi; add ax, si
    db 0xEB, body_c - $ - 2
align 16, db 0x90
    times 5 db 0x90
body_c:
    db 0x8E, 0xC2                       ; mov es, dx: protected mode: the descriptor; real and V86 mode: DX * 16
    db 0x26, 0x02, 0x07                 ; add al, [es:edi]; add al, [es:bx]
    db 0xEB, body_d - $ - 2
align 16, db 0x90
    times 10 db 0x90
body_d:
    db 0x66, 0x05, 0x22, 0x22, 0x40, 0x40   ; add ax, 2222h / inc eax / inc eax; add eax, 40402222h
    db 0xFE, 0xC9                       ; dec cl
    db 0x75, body_a - $ - 2             ; jnz body_a
    db 0xFF, 0xE5                       ; jmp ebp; jmp bp

%macro REGS 1                           ; what the body begins with; %1: where the program goes on
    xor eax, eax
    mov cl, TURNS
    mov dx, 0x10
    mov ebx, VAL
    mov edi, VAL
    mov ebp, %1
%endmacro
%macro CHECK 2                          ; %1: the sum expected, %2: the width of the code here
    mov dword [WANT], %1
    cmp eax, %1
    jne near bad%2
    inc dword [RUN]
%endmacro
%macro SETPE 1                          ; %1: CR_P or CR_R
    mov esi, [%1]
    mov cr0, esi
%endmacro
%macro TOV86 0                          ; IRETD to the body in V86 mode, IOPL 3
    push dword 0
    push dword 0
    push dword 0
    push dword 0
    push dword 0
    push dword STACK3
    push dword 0x00023002
    push dword CODEB >> 4
    push dword body
    iretd
%endmacro
%macro FROMV86 0                        ; behind an interrupt out of V86 mode: DS was emptied, nine double words on the stack
    mov si, 0x10
    mov ds, si
    add esp, 36
%endmacro

align 16
begin:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, STACK0
    mov byte [VAL], 0x35
    mov byte [VAL + 0x100], 0x6C
    mov dword [RUN], 0
    mov word [LEFT], LOOPS
    mov eax, cr0
    and al, 0xFE
    mov [CR_R], eax
    or al, 1
    mov [CR_P], eax
    lgdt [cs:gdtr]
    lidt [cs:idtr]
    SETPE CR_P
    jmp short .p
.p: mov ax, 0x20
    ltr ax
    SETPE CR_R
    jmp short .r
.r: REGS bk0
    jmp near body_a
bk0:CHECK X_REAL, 16

again:
    REGS bk1                            ; real mode -> 16 bits: MOV CR0
    SETPE CR_P
    jmp near body_a
bk1:CHECK X_16, 16
    REGS bk2                            ; 16 -> 32 bits: JMP
    jmp 0x08:body
bits 32
bk2:CHECK X_32, 32
    REGS bk3                            ; 32 -> 16 bits: JMP
    jmp 0x18:body
bits 16
bk3:CHECK X_16, 16
    REGS bk4                            ; 16 -> 32 bits: CALL
    call 0x08:body
bits 32
bk4:add esp, 4
    CHECK X_32, 32
    REGS bk5                            ; 32 -> 16 bits: CALL
    call 0x18:body
bits 16
bk5:add esp, 8
    CHECK X_16, 16
    REGS bk6                            ; 16 -> 32 bits: RET
    push word 0x08
    push word body
    retf
bits 32
bk6:CHECK X_32, 32
    REGS bk7                            ; 32 -> 16 bits: RET
    push dword 0x18
    push dword body
    retf
bits 16
bk7:CHECK X_16, 16
    REGS bk8                            ; 16 -> 32 bits: IRET
    pushf
    push word 0x08
    push word body
    iret
bits 32
bk8:CHECK X_32, 32
    REGS bk9                            ; 32 -> 16 bits: IRET
    pushfd
    push dword 0x18
    push dword body
    iretd
bits 16
bk9:CHECK X_16, 16
    REGS bk10                           ; 16 -> 32 bits: INT
    int 0x40
bits 32
bk10:
    add esp, 12
    CHECK X_32, 32
    REGS bk11                           ; 32 bits -> V86: IRET
    TOV86
bits 16
bk11:
    CHECK X_V86, 16
    REGS bk12                           ; V86 -> 16 bits: INT
    int 0x43
bk12:
    FROMV86
    CHECK X_16, 16
    REGS bk13                           ; 16 bits -> V86: IRET
    TOV86
bk13:
    CHECK X_V86, 16
    REGS bk14                           ; V86 -> 32 bits: INT
    int 0x42
bits 32
bk14:
    FROMV86
    CHECK X_32, 32
    REGS bk15                           ; 32 -> 16 bits: INT
    int 0x41
bits 16
bk15:
    add esp, 12
    CHECK X_16, 16
    REGS bk16                           ; 16 bits -> real mode: MOV CR0
    SETPE CR_R
    jmp near body_a
bk16:
    jmp (CODEB >> 4):.n
.n: CHECK X_REAL, 16
    REGS bk17                           ; real mode -> 32 bits: MOV CR0, JMP
    SETPE CR_P
    jmp 0x08:body
bits 32
bk17:
    CHECK X_32, 32
    REGS bk18                           ; 32 bits -> real mode: JMP, MOV CR0
    jmp 0x18:.n
bits 16
.n: SETPE CR_R
    jmp near body_a
bk18:
    jmp (CODEB >> 4):.n
.n: CHECK X_REAL, 16
    REGS bk19                           ; real mode -> 16 bits: LMSW
    mov esi, [CR_P]
    lmsw si
    jmp near body_a
bk19:
    CHECK X_16, 16
    REGS bk20                           ; 16 bits -> real mode
    SETPE CR_R
    jmp near body_a
bk20:
    jmp (CODEB >> 4):.n
.n: CHECK X_REAL, 16
    dec word [LEFT]
    jnz near again

    mov eax, [RUN]
    out DATA_PORT, eax
    mov al, 0x01
    out STATUS_PORT, al
.h: hlt
    jmp .h

%macro BAD 0
    mov ebx, eax
    mov eax, [RUN]
    out DATA_PORT, eax
    mov eax, ebx
    out DATA_PORT, eax
    mov eax, [WANT]
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
%%h:hlt
    jmp %%h
%endmacro
bad16:
    BAD
bits 32
bad32:
    BAD
