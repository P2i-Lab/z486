; p2i_sslim.asm - P2i Lab (roomq, the Fast core): protected mode with a 16-bit stack whose limit changes: SS is loaded, with MOV SS, POP SS and
; LSS, between a large segment and small ones, also while SP lies beyond the small one's limit, and back, with a POP, two, a PUSH and a
; POP, or a NOP right behind (the room of the stack comes from a register: z486.sv "P2I ROOMQ"). No access goes past a limit.
; Port E4: EBX and SP after each case. Status port E0: 01 at the end.
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODE_BASE   equ 0x00010000
DATA        equ 0x00020000
STK         equ 0x00030000
CNT         equ DATA + 0x10
FARP        equ DATA + 0x20             ; SP and SS for LSS
align 8
gdt:
    dq 0
    dq 0x00cf9b010000ffff     ; 0x08: code, base 0x00010000
    dq 0x00cf93000000ffff     ; 0x10: data, base 0
    dq 0x000093030000ffff     ; 0x18: stack of 64 KB, 16 bits, base STK
    dq 0x00009303000003ff     ; 0x20: stack of 1 KB, 16 bits, the same base
    dq 0x00009303000007ff     ; 0x28: stack of 2 KB
gdt_end:
gdt_desc:
    dw gdt_end - gdt - 1
    dd CODE_BASE + gdt
align 8
idt:
%rep 12
    dq 0
%endrep
    dq 0
idt_end:
times 0x300 - ($ - $$) db 0
start:
    cli
    cld
    lgdt [cs:gdt_desc]
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    xor esi, esi
    mov edi, STK                        ; the stack's words: their own offsets
    xor eax, eax
fill:
    mov [edi + eax], eax
    add eax, 4
    cmp eax, 0x1000
    jb fill
    mov dword [DATA], 3
    mov dword [CNT], 0
    jmp round
send:                                   ; (near call on the 16-bit stack; keeps EBX, ECX)
    mov eax, ebx
    out DATA_PORT, eax
    mov eax, ecx
    out DATA_PORT, eax
    ret
; MOV SS to the small stack and back with SP beyond its limit, then what reads the stack
%macro BACK 2                           ; SP, the instructions behind
    mov ax, 0x18
    mov ss, ax
    mov sp, %1
    mov bx, 0x20
    mov cx, 0x18
    nop
    nop
    mov ss, bx                          ; SP lies beyond the limit now
    mov ss, cx                          ; and inside it again
    %2
    xor ecx, ecx
    mov cx, sp
    mov sp, 0x0800
    call send
%endmacro
%macro SMALL 2                          ; SP inside both
    mov ax, 0x18
    mov ss, ax
    mov sp, %1
    mov dx, 0x20
    nop
    nop
    mov ss, dx
    %2
    xor ecx, ecx
    mov cx, sp
    mov dx, 0x18
    mov ss, dx
    mov sp, 0x0800
    call send
%endmacro
%macro LS 3                             ; LSS: SP and SS together
    mov word [FARP], %1
    mov word [FARP + 2], %2
    mov dx, 0x18
    nop
    o16 lss sp, [FARP]
    %3
    xor ecx, ecx
    mov cx, sp
    mov ss, dx
    mov sp, 0x0800
    call send
%endmacro
%macro P2 0
    pop ebx
    pop ecx
    add ebx, ecx
%endmacro
%macro P16 0
    pop bx
    pop cx
    add ebx, ecx
%endmacro
%macro PP 0
    push esi
    pop ebx
%endmacro
%macro PS 0
    mov dword [STK + 0x3F0], 0x28
    pop ss
    pop ebx
%endmacro
round:
    BACK 0x0500, {pop ebx}
    BACK 0x0500, {P2}
    BACK 0x0400, {P16}
    BACK 0x07F0, {PP}
    BACK 0x0500, {nop}
    SMALL 0x0100, {pop ebx}
    SMALL 0x03F8, {P2}
    SMALL 0x03F0, {P16}
    SMALL 0x03FC, {pop ebx}
    SMALL 0x0200, {PP}
    SMALL 0x03F0, {PS}
    LS 0x0200, 0x20, {pop ebx}
    LS 0x07F8, 0x28, {P2}
    LS 0x0700, 0x18, {pop ebx}
    LS 0x03FC, 0x20, {pop ebx}
    mov dword [STK + 0x3F0], 0x3F0
    inc esi
    dec dword [DATA]
    jnz near round
    mov al, 1
    out STATUS_PORT, al
    hlt
    jmp $
