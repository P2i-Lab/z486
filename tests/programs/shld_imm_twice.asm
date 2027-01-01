; shld_imm_twice.asm - two SHLD/SHRD by an immediate in a row on ESI, EDI or EBP
;
; 0F A4 and 0F AC have even opcodes but no byte registers. The rules that
; compare an instruction's registers with those of the one before took ESP..EDI
; for the halves of EAX..EBX (as for a byte instruction): the second double
; shift saw no dependence and could take the register's old value. That showed
; only when the two were issued without a clock between them, as happens when
; they come straight from memory: the pairs stand here at every place of a
; cache line, with 0 to 3 instructions between them and the loads, and the
; first pass finds none of them in the caches.
;
; Port E4, if it fails: the number of the pair (1 to 128), then its result.

BITS 32
ORG 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

%assign N 1
%macro PAIR 5                           ; register, other register, first and second instruction, result
    mov %1, 0x92345678
    mov %2, 0x9ABCDEF1
    times ((N - 1) / 4) % 4 nop
    %3 %1, edx, 4
    %4 %1, %2, 8
    mov eax, N
    mov ebx, %1
    cmp ebx, %5
    jne near fail
%assign N N + 1
%endmacro

start:
    mov esp, 0x3F000
    mov edx, 0xC0000000
    mov ecx, 3                          ; the later passes run from the caches
again:
%rep 32
    PAIR esi, edi, shld, shld, 0x45678C9A   ; 2345678C, then
    PAIR edi, esi, shrd, shrd, 0xF1092345   ; 09234567, then
    PAIR ebp, esi, shld, shrd, 0xF1234567   ; 2345678C, then
    PAIR esi, edi, shrd, shld, 0x2345679A   ; 09234567, then
%endrep
    dec ecx
    jnz near again

    mov al, 1
    out STATUS_PORT, al
    hlt
fail:
    out DATA_PORT, eax
    mov eax, ebx
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
