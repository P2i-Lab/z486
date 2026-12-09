; p2i_bjh.asm (P2i Lab, 2026-12-09): Jcc patterns for the Fast core's bjh rule (a 2-bit counter by
; the Jcc opcode's linear bits 7:2: a Jcc predicted not taken no longer halts the sequential prefetch
; (bjcc) nor asks for its target line). The rule changes only the prefetch timing: every part must take
; the same path with and without it (+p2i_bjh_off, HEAD's cycles exactly). The cycles of the whole
; program show the gain (part 1: a never-taken backward rel32 Jcc whose fall-through starts a new line).
; The "P2I BJH" checks in z486.sv stop a broken version (+p2i_bjh_flip inverts the hint). Port E4: one
; word per part (its counter); status 1 when every counter is right, FFh otherwise.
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
    ; (1) a never-taken backward rel32 Jcc in a loop, its fall-through code on the next lines: 300 turns
    xor ebx, ebx
    xor edx, edx
    mov ecx, 300
    jmp short .l1
align 16
.b1:
    add edx, 1000                           ; never reached
    jmp short .n1
align 16
.l1:
    inc ebx
    test ebx, 0x40000000
    jnz near .b1                            ; backward, never taken
.n1:
    add edx, 3
    add edx, 5
    add edx, 7
    add edx, 11
    add edx, 13
    add edx, 17
    add edx, 19
    add edx, 23
    dec ecx
    jnz near .l1                            ; backward, taken 299 times
    CHECK ebx, 300
    CHECK edx, 300 * 98
    ; (2) a taken short back edge, tight loop: 500 turns
    xor ebx, ebx
    mov ecx, 500
.l2:
    inc ebx
    dec ecx
    jnz short .l2
    CHECK ebx, 500
    ; (3) a Jcc taken every other turn (the counter swings), forward rel8: 200 turns
    xor ebx, ebx
    xor edx, edx
    mov ecx, 200
.l3:
    test ecx, 1
    jz short .f3
    add edx, 2
.f3:
    inc ebx
    dec ecx
    jnz short .l3
    CHECK ebx, 200
    CHECK edx, 200
    ; (4) an inner loop of 3 turns entered and left 100 times (its back edge mispredicted at every exit)
    xor ebx, ebx
    mov esi, 100
.o4:
    mov ecx, 3
.l4:
    inc ebx
    dec ecx
    jnz short .l4
    dec esi
    jnz near .o4
    CHECK ebx, 300
    ; (5) a forward rel32 Jcc never taken, then always taken (the counter turns): 2 x 60 turns
    xor ebx, ebx
    xor edx, edx
    mov ecx, 120
.l5:
    cmp ecx, 60
    ja near .f5                             ; taken for ecx 120..61, then not taken
    add edx, 1
    times 40 nop
.f5:
    inc ebx
    dec ecx
    jnz near .l5
    CHECK ebx, 120
    CHECK edx, 60
    mov al, 1
    out STATUS_PORT, al
    hlt

fail:
    mov al, 0xff
    out STATUS_PORT, al
    hlt

times 0x1000 - ($ - $$) db 0
