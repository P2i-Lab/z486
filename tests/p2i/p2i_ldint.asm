; p2i_ldint.asm - P2i Lab, 2026-12-17: an interrupt right behind a load that keeps its microcode words (real mode)
;
; MOV AL / AX / EAX from an absolute address whose segment is not flat, and POP at the end of a 16-bit stack, read through
; OPR_R; when an interrupt takes the place of the next instruction (a direct load, which would have shadowed the write), the
; register still has to be written before the handler uses OPR_R (data_unit.sv gw_in_v, bswsrc). Each of 400 turns asks for one
; interrupt after another delay, every other one at the load's own boundary (signal 4 of the bench), and runs the same 24 loads;
; their sum must be the one found without interrupts, and one interrupt must have come.
; Port E4: the sum, the turns whose sum differs (0), the interrupts taken. Port E0: 01 passed, FF failed.

BITS 16
org 0

STATUS_PORT    equ 0xE0
DATA_PORT      equ 0xE4
SIGNAL_PORT    equ 0xE8
SIG_CYC_PORT   equ 0xEC
SIG_INSTR_PORT equ 0xF0
SIG_VEC_PORT   equ 0xF4
INTR_VECTOR    equ 0x20
TURNS          equ 400

SEG_D     equ 0x2000
SEG_STACK equ 0x7000
V_CNT     equ 0x8000                ; SS-relative: interrupts taken
V_BAD     equ 0x8004                ; turns with another sum
V_REF     equ 0x8008                ; the sum without interrupts
V_TURN    equ 0x800C
V_SP      equ 0x8010

%macro MIX 1                        ; EDI: the sum of everything read, in order
    add edi, %1
    rol edi, 3
%endmacro

%macro LOADS 1                      ; the loads under test; %1: where in the data
    mov eax, [%1]
    mov ebx, [si + %1 + 4]
    MIX eax
    MIX ebx
    mov ax, [%1 + 8]
    mov ecx, [si + %1 + 12]
    MIX eax
    MIX ecx
    mov al, [%1 + 17]
    mov dl, [si + %1 + 18]
    mov [si + 0x900], eax
    MIX eax
    MIX edx
    mov eax, [%1 + 20]
    mov eax, [si + %1 + 24]
    MIX eax
    mov eax, [%1 + 28]
    mov bx, [si + %1 + 2]
    mov ecx, eax
    MIX ecx
    MIX ebx
    mov ax, [%1 + 33]               ; across two double words
    mov bh, [si + %1 + 35]
    MIX eax
    MIX ebx
%endmacro

start:
    cli
    cld
    mov ax, SEG_STACK
    mov ss, ax
    mov sp, 0x7FF0
    xor eax, eax
    mov [ss:V_CNT], eax
    mov [ss:V_BAD], eax
    mov [ss:V_REF], eax
    mov [ss:V_TURN], eax

    xor ax, ax                      ; IVT entry 20h
    mov es, ax
    mov word [es:INTR_VECTOR * 4], irq_handler
    mov [es:INTR_VECTOR * 4 + 2], cs
    mov al, INTR_VECTOR
    out SIG_VEC_PORT, al
    xor ax, ax
    out SIG_INSTR_PORT, ax

    mov ax, SEG_D                   ; the data
    mov ds, ax
    mov es, ax
    xor bx, bx
    mov cx, 1024
    mov eax, 0x0F1E2D3C
fill:
    mov [bx], eax
    add eax, 0x9E3779B9
    rol eax, 7
    add bx, 4
    dec cx
    jnz fill

    call turn                       ; warm, then the reference
    call turn
    mov [ss:V_REF], edi

    mov word [ss:V_TURN], TURNS
next_turn:
    mov ax, [ss:V_TURN]             ; the delay: 8 to 250 cycles, another at each turn
    imul ax, ax, 37
    and ax, 0xFF
    cmp ax, 8
    jae .d_ok
    add ax, 8
.d_ok:
    out SIG_CYC_PORT, ax
    mov edx, [ss:V_CNT]
    push edx
    sti
    mov ax, [ss:V_TURN]
    and ax, 1
    jz .boundary
    mov al, 1                       ; after the delay
    jmp .ask
.boundary:
    mov al, 4                       ; at a load's boundary
.ask:
    out SIGNAL_PORT, al
    call turn
    mov ecx, 3000                   ; a late one lands here
.wait:
    mov edx, [ss:V_CNT]
    pop eax
    push eax
    cmp edx, eax
    jne .came
    dec ecx
    jnz .wait
    inc dword [ss:V_BAD]            ; it never came
.came:
    cli
    pop eax
    cmp edi, [ss:V_REF]
    je .same
    inc dword [ss:V_BAD]
.same:
    dec word [ss:V_TURN]
    jnz next_turn

    mov eax, [ss:V_REF]
    out DATA_PORT, eax
    mov eax, [ss:V_BAD]
    out DATA_PORT, eax
    mov eax, [ss:V_CNT]
    out DATA_PORT, eax
    cmp dword [ss:V_BAD], 0
    jne failed
    cmp dword [ss:V_CNT], TURNS
    jne failed
    mov al, 0x01
    out STATUS_PORT, al
    hlt
failed:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

; the loads of one turn: EDI = their sum
turn:
    xor edi, edi
    xor si, si
    xor edx, edx
    LOADS 0x100
    LOADS 0x3A1                     ; odd addresses
    LOADS 0x7DE                     ; across a line
    mov dword [ss:0x0004], 0x12345678   ; (an interrupt's frame lands below SP: each word is read before one can)
    mov dword [ss:0x0008], 0x9ABCDEF0
    mov [ss:V_SP], sp               ; POP at the very end of a 16-bit stack
    mov sp, 0x0004
    pop eax
    mov ebx, [si + 0x48]
    MIX eax
    MIX ebx
    pop ax
    mov bx, [si + 0x40]
    MIX eax
    MIX ebx
    pop cx
    mov edx, [si + 0x44]
    MIX ecx
    MIX edx
    mov sp, [ss:V_SP]
    ret

irq_handler:
    inc dword [ss:V_CNT]
    iret

    times 0x1000 - ($ - $$) db 0x90
