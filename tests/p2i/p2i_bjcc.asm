; p2i_bjcc.asm (P2i Lab, 2026-12-04): Jcc in both directions and in all three sizes (rel8, rel32, and
; rel16 with 66h), taken and not taken, for the Fast core's bjcc rule (a backward Jcc halts the
; sequential prefetch as JMP / CALL rel do). The rule changes only the prefetch timing: every part must
; take the same path with and without it (+p2i_bjcc_off). The "P2I BJCC" check in decoder.sv must stop
; a broken version (+p2i_bjcc_break reads a rel8 sign from bit 14: the forward rel8 Jcc of 64..127
; bytes in parts 3 and 4 then look backward). Port E4: one word per part (its counter); status 1 when
; every counter is right, FFh otherwise.
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
times 0x400 - ($ - $$) db 0xCC

%macro CHECK 2
    mov eax, %1
    out DATA_PORT, eax
    cmp %1, %2
    jne fail
%endmacro

start:
    mov esp, 0x00070000
    ; (1) backward rel8 loop, a short body: 37 turns
    xor ebx, ebx
    mov ecx, 37
.l1:
    inc ebx
    dec ecx
    jnz .l1
    CHECK ebx, 37
    ; (2) backward rel8 loop near -128 (displacement 0A2h: bit 7 set, bit 6 clear): 9 turns
    xor ebx, ebx
    mov ecx, 9
.l2:
    inc ebx
    times 90 nop
    dec ecx
    jnz short .l2
    CHECK ebx, 9
    ; (3) forward rel8 Jcc taken over 104 bytes (displacement 68h: bit 6 set): 5 turns
    xor ebx, ebx
    mov ecx, 5
.l3:
    xor eax, eax
    jz short .f3
    times 98 nop
    add ebx, 1000
.f3:
    inc ebx
    dec ecx
    jnz near .l3
    CHECK ebx, 5
    ; (4) forward rel8 Jcc NOT taken, displacement 4Bh (bit 6 set): 4 turns
    xor ebx, ebx
    mov ecx, 4
.l4:
    or eax, 1
    jz short .f4
    inc ebx
    times 74 nop
.f4:
    dec ecx
    jnz near .l4
    CHECK ebx, 4
    ; (5) backward rel32 loop (0F 85, body over 128 bytes): 6 turns
    xor ebx, ebx
    mov ecx, 6
.l5:
    inc ebx
    times 140 nop
    dec ecx
    jnz near .l5
    CHECK ebx, 6
    ; (6) forward rel32 Jcc taken over 206 bytes, in a backward rel32 loop: 3 turns
    xor ebx, ebx
    mov ecx, 3
.l6:
    xor eax, eax
    jz near .f6
    add ebx, 1000
    times 200 nop
.f6:
    inc ebx
    dec ecx
    jnz near .l6
    CHECK ebx, 3
    ; (7) backward rel16 loop (66 0F 85 disp16; the code is below 64 KB): 7 turns
    xor ebx, ebx
    mov ecx, 7
.l7:
    inc ebx
    dec ecx
    jnz near word .l7
    CHECK ebx, 7
    ; (8) forward rel16 Jcc taken
    xor ebx, ebx
    xor eax, eax
    jz near word .f8
    add ebx, 1000
.f8:
    inc ebx
    CHECK ebx, 1
    ; (9) a backward Jcc that is never taken (the fall-through after a halted prefetch): 5 turns
    xor ebx, ebx
    mov ecx, 5
    jmp short .s9
.b9:
    add ebx, 1000
.s9:
    or eax, 1
    jz short .b9
    inc ebx
    dec ecx
    jnz short .s9
    CHECK ebx, 5
    ; (10) a backward rel8 loop behind a slow instruction (DIV): the Jcc waits in D1 / D2: 6 turns
    xor ebx, ebx
    mov ecx, 6
    mov esi, 7
.l10:
    mov eax, 1000
    xor edx, edx
    div esi
    add ebx, eax
    dec ecx
    jnz .l10
    CHECK ebx, 852
    mov al, 1
    out STATUS_PORT, al
    hlt
fail:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
