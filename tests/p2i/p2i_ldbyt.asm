; p2i_ldbyt.asm - P2i Lab: byte and word loads in their less common places, each read back in several ways:
;  1. a byte loaded into AH, CH, DH or BH and used at once as an ALU instruction's destination or source;
;  2. MOVSX and MOVZX of negative and positive bytes and words from every byte of a double word, used at once, one and two
;     instructions later, and after the register's write;
;  3. a load that goes past its segment's limit right before a store across two double words: the store must not happen before
;     the load has been restarted, and then it must;
;  4. I/O writes right before and right behind memory writes of other data.
; Port E4: every value read back. Status port E0: 01 pass, else a failure (its number is sent to port E4 first).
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
    push eax
    inc dword [CODE_BASE + gp_count]
    mov eax, [ebp + 0x100]              ; the store's two double words as they are when the load faults
    mov [CODE_BASE + gp_m0], eax
    mov eax, [ebp + 0x104]
    mov [CODE_BASE + gp_m1], eax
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
gp_m0:    dd 0
gp_m1:    dd 0
align 4
bytes_t:  db 0x81, 0x7E, 0xF3, 0x04, 0x80, 0xFF, 0x00, 0xC5
times 0x200 - ($ - $$) db 0x90
start:
    cli
    lgdt [cs:gdt_desc]
    lidt [cs:idt_desc]
    mov esp, 0x38000
    mov ebp, DATA
    mov dword [CODE_BASE + rounds], 3         ; the first round with cold caches
round:
; 1. the high byte registers
%macro HB 3                                   ; register, a low register, an ALU instruction
    mov eax, 0x11223344
    mov ebx, 0x55667788
    mov ecx, 0x99AABBCC
    mov edx, 0xDDEEFF10
    mov %1, [CODE_BASE + bytes_t + 5]
    %3 %1, %2
    call send4
    mov eax, 0x11223344
    mov ebx, 0x55667788
    mov ecx, 0x99AABBCC
    mov edx, 0xDDEEFF10
    mov %1, [CODE_BASE + bytes_t + 2]
    %3 %2, %1
    call send4
    mov eax, 0x11223344
    mov ebx, 0x55667788
    mov ecx, 0x99AABBCC
    mov edx, 0xDDEEFF10
    mov %1, [CODE_BASE + bytes_t + 7]
    nop
    %3 %1, %1
    call send4
%endmacro
    HB ah, bl, add
    HB bh, al, sub
    HB ch, dl, xor
    HB dh, cl, adc
    HB ah, al, cmp
    HB bh, bl, or
    HB ch, cl, and
    HB dh, dl, sbb
; 2. sign and zero extension, from each byte
%macro EXT 4                                  ; instruction, register, size, place
    mov %2, 0
    mov esi, CODE_BASE + bytes_t
    %1 %2, %3 [esi + %4]                      ; used at once
    add %2, 1
    movsx eax, %2
    call send
    %1 %2, %3 [esi + %4]                      ; one later
    nop
    sub %2, 3
    movsx eax, %2
    call send
    %1 %2, %3 [esi + %4]                      ; two later, after the register's write
    nop
    nop
    nop
    movsx eax, %2
    call send
%endmacro
%macro EXT32 3                                ; the same for a 32-bit register
    mov esi, CODE_BASE + bytes_t
    xor ebx, ebx
    %1 ebx, %2 [esi + %3]
    add ebx, 1
    mov eax, ebx
    call send
    %1 ebx, %2 [esi + %3]
    nop
    sub ebx, 3
    mov eax, ebx
    call send
    %1 ebx, %2 [esi + %3]
    nop
    nop
    nop
    mov eax, ebx
    call send
    %1 ebx, %2 [esi + %3]
    mov [ebp + 0x80], ebx
    mov eax, [ebp + 0x80]
    call send
%endmacro
%assign o 0
%rep 8
    EXT movsx, bx, byte, o
    EXT movzx, cx, byte, o
    EXT32 movsx, byte, o
    EXT32 movzx, byte, o
%assign o o+1
%endrep
%assign o 0
%rep 6
    EXT32 movsx, word, o
    EXT32 movzx, word, o
%assign o o+1
%endrep
; 3. a load past its limit, then a store across two double words
%macro XF 3                                   ; the load, the store, the bytes stored
    mov dword [ebp + 0x100], 0x01020304
    mov dword [ebp + 0x104], 0x05060708
    mov ax, 0x18
    mov es, ax
    mov edi, 0x2000
    mov esi, 0x2000
    mov ebx, 0xA1B2C3D4
    %1
    %2
    call send
    mov eax, [CODE_BASE + gp_m0]
    call send
    cmp eax, 0x01020304
    jne near fail
    mov eax, [CODE_BASE + gp_m1]
    call send
    cmp eax, 0x05060708
    jne near fail
    mov eax, [ebp + 0x100]
    call send
    mov eax, [ebp + 0x104]
    call send
%endmacro
    mov dword [0x2000], 0x31415926
    XF {mov eax, [es:edi]}, {mov [ebp + 0x102], ebx}, 4
    XF {mov eax, [es:edi]}, {mov [ebp + 0x103], bx}, 2
    XF {movzx eax, byte [es:edi]}, {mov [ebp + 0x101], ebx}, 4
    XF {cmp eax, [es:edi]}, {mov [ebp + 0x103], ebx}, 4
    XF {add eax, [es:edi]}, {mov dword [ebp + 0x102], 0x77665544}, 4
    XF {mov eax, [es:edi]}, {mov word [ebp + 0x103], 0x9988}, 2
; 4. I/O writes beside memory writes
    mov eax, 0x10203040
    mov ebx, 0xFEDCBA98
    mov ecx, 0x0F0F0F0F
    mov esi, ebp
    mov edx, DATA_PORT
    out dx, eax
    mov [esi + 0x200], ebx
    out dx, eax
    push ebx
    mov eax, ebx
    out dx, eax
    mov [esi + 0x203], ecx                    ; across two double words
    out dx, eax
    add [esi + 0x200], ecx
    mov eax, ecx
    out dx, eax
    push ecx
    push ebx
    out dx, eax
    pop eax
    out dx, eax
    pop eax
    out dx, eax
    pop eax
    out dx, eax
    mov eax, [esi + 0x200]
    out dx, eax
    mov eax, [esi + 0x204]
    out dx, eax
    dec dword [CODE_BASE + rounds]
    jnz near round
    cmp dword [CODE_BASE + gp_count], 18
    jne fail
    mov al, 1
    out STATUS_PORT, al
    hlt
fail:
    mov eax, 0xBAD00000
    out DATA_PORT, eax
    mov al, 0xF1
    out STATUS_PORT, al
    hlt
send:                                         ; EAX
    push edx
    mov edx, DATA_PORT
    out dx, eax
    pop edx
    ret
send4:
    pushfd
    push edx
    mov edx, DATA_PORT
    out dx, eax
    mov eax, ebx
    out dx, eax
    mov eax, ecx
    out dx, eax
    pop eax
    out dx, eax
    pop eax
    and eax, 0x8D5
    out dx, eax
    ret
align 4
rounds: dd 0
