; p2i_ldwbf.asm - P2i Lab: a load right before an instruction whose own memory access faults at once (a limit fault in its first
; word). The load is older: its register (or its flags) must hold the loaded value when the fault's handler runs and after the
; restart. Each case runs the pair 8 times in a loop; in turn 3 the second instruction goes past the 4 KB limit of selector 18h
; (#GP; the handler loads a flat ES and the instruction restarts).
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODE_BASE   equ 0x00010000
DATA        equ 0x00020000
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
gp_handler:
    mov [CODE_BASE + gp_eax], eax
    push eax
    mov eax, [esp + 16]                 ; EFLAGS of the frame (EAX, error code, EIP, CS)
    mov [CODE_BASE + gp_fl], eax
    inc dword [CODE_BASE + gp_count]
    mov ax, 0x10
    mov es, ax
    pop eax
    add esp, 4
    iretd
align 8
idt:
    times 13 dq 0
    dw gp_handler
    dw 0x0008
    db 0
    db 0x8e
    dw 0
idt_end:
idt_desc:
    dw idt_end - idt - 1
    dd CODE_BASE + idt
align 4
gp_count: dd 0
gp_eax:   dd 0
gp_fl:    dd 0
two_f:    dd 0x40000000
bval:     dd 0x11223344
times 0x200 - ($ - $$) db 0x90
start:
    cli
    lgdt [cs:gdt_desc]
    lidt [cs:idt_desc]
    mov esp, 0x38000
    mov ebp, DATA
; PAIR n, "the load", "the second instruction", the value expected in EAX
%macro PAIR 4
    mov ecx, 8
%%l:
    mov ax, 0x18
    mov es, ax
    mov esi, CODE_BASE + two_f
    mov edi, 0x800
    cmp ecx, 3
    jne %%a
    mov edi, 0x2000
%%a:
    mov ebx, 5
    mov eax, 0x77777777
    mov edx, (%1 << 8) + 1
    %2
    %3
    cmp eax, %4
    jne fail
    cmp ecx, 3
    jne %%b
    mov edx, (%1 << 8) + 2
    cmp dword [CODE_BASE + gp_count], %1
    jne fail
    mov edx, (%1 << 8) + 3
    cmp dword [CODE_BASE + gp_eax], %4
    jne fail
%%b:
    dec ecx
    jnz %%l
%endmacro
    PAIR 1, {mov eax, [esi]}, {mov [es:edi], ebx}, 0x40000000
    PAIR 2, {movzx eax, byte [esi + 3]}, {mov [es:edi], ebx}, 0x40
    PAIR 3, {add eax, [esi]}, {mov [es:edi], ebx}, 0xB7777777
    PAIR 4, {mov eax, [esi]}, {add [es:edi], ebx}, 0x40000000
    PAIR 5, {mov eax, [esi]}, {mov ebx, [es:edi]}, 0x40000000
    PAIR 6, {mov eax, [esi]}, {inc dword [es:edi]}, 0x40000000
    PAIR 7, {mov al, [esi + 4]}, {mov byte [es:edi], 1}, 0x77777744
    PAIR 8, {mov eax, [esi]}, {fld dword [es:edi]}, 0x40000000
    fninit
    PAIR 9, {mov eax, [esi]}, {fadd qword [es:edi]}, 0x40000000
    PAIR 10, {mov eax, [esi]}, {fst dword [es:edi]}, 0x40000000
; the flags of a direct CMP
    mov ecx, 8
.fl:
    mov ax, 0x18
    mov es, ax
    mov edi, 0x800
    cmp ecx, 3
    jne .fa
    mov edi, 0x2000
.fa:
    mov edx, 0x0B01
    cmp ecx, 100                        ; ZF = 0
    cmp dword [esi], 0x40000000         ; ZF = 1
    mov [es:edi], ebx
    jne fail
    dec ecx
    jnz .fl
    mov edx, 0x0B02
    test dword [CODE_BASE + gp_fl], 0x40
    jz fail
    mov edx, 0x0B03
    cmp dword [CODE_BASE + gp_count], 11
    jne fail
    mov eax, 0x600D
    mov dx, DATA_PORT
    out dx, eax
    mov dx, STATUS_PORT
    mov al, 1
    out dx, al
    hlt
fail:
    mov ebx, eax
    mov eax, edx
    mov dx, DATA_PORT
    out dx, eax
    mov eax, ebx
    out dx, eax
    mov eax, [CODE_BASE + gp_eax]
    out dx, eax
    mov eax, [CODE_BASE + gp_count]
    out dx, eax
    mov dx, STATUS_PORT
    mov al, 0xFF
    out dx, al
    hlt
