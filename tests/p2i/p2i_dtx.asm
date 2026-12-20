; p2i_dtx.asm (P2i Lab, 2026-12-20): a branch's target whose instruction goes on in the next line, when that next line changes.
; The Fast core keeps such an instruction decoded (dtx: decoder.sv "DECODED TARGETS", prefetch.sv); it is right only while both lines
; are the ones it was decoded from. Here its last byte, in the second line (C), is written before every pass. Lines: A (NOPs, entered
; at each of its sixteen places), B (k NOPs, the branch, its target T = MOV EAX,imm32 at offset 12 to 15), C (the end of T). The
; prefetch brings C back while B runs, and the branch asks for its target's entry in the same clocks: the places and the k put the
; one before, beside and behind the other.
; Kinds: 0 the branch is JMP, 1 JZ (taken), 2 JMP with the store just before it, in B.
; Port E4: the hash of the values of each case, the number of passes; after a failure FA11FA11, the case, the place, passes left, EAX,
; the value expected. Status port E0: 01 pass, FF fail. +p2i_dtx_off gives the same words; +p2i_dtx_break=1, 2, 3 must fail.
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CSB   equ 0x00010000                    ; the code segment's base
VAR   equ 0x00030000
V_C   equ VAR + 0x10                    ; the case's number
V_N   equ VAR + 0x14                    ; passes

start:
    mov esp, 0x0000F000
    cld
    mov dword [V_N], 0
    mov esi, 0x5A17C3E1
    xor ebp, ebp

%assign NC 0
%macro CASE 3                           ; offset of T in its line, k, kind
    mov dword [V_C], NC
    xor ebx, ebx                        ; the place of the entry in A
%%ent:
    mov ecx, 5                          ; passes
%%it:
    add esi, 0x35010107
    mov edx, esi
    shr edx, 24                         ; DL: the new last byte
    mov edi, edx
    shl edi, 24
    or edi, 0x00345678                  ; what EAX must be
%if %3 != 2
    mov [CSB + %%t + 4], dl
%endif
    lea eax, [ebx + %%a]
    cmp eax, eax
    jmp eax
    align 16, db 0x90
%%a: times 16 db 0x90
%%b:
%if %3 == 2
    mov [CSB + %%t + 4], dl
%endif
    times %2 db 0x90
%if %3 == 1
    jz short %%t
%else
    jmp short %%t
%endif
    times (%1 - ($ - %%b)) db 0xCC
%%t:
    mov eax, 0x00345678
    cmp eax, edi
    jne near %%bad
    lea ebp, [ebp + ebp * 4]
    add ebp, eax
    inc dword [V_N]
    dec ecx
    jnz near %%it
    inc ebx
    cmp ebx, 16
    jb near %%ent
    mov eax, ebp
    out DATA_PORT, eax
    jmp short %%end
%%bad:
    jmp near fail
%%end:
%assign NC NC + 1
%endmacro

    CASE 12, 0, 0
    CASE 12, 1, 0
    CASE 12, 2, 0
    CASE 12, 3, 0
    CASE 12, 4, 0
    CASE 12, 5, 0
    CASE 12, 6, 0
    CASE 12, 7, 0
    CASE 12, 8, 0
    CASE 12, 9, 0
    CASE 12, 10, 0
    CASE 12, 0, 1
    CASE 12, 2, 1
    CASE 12, 4, 1
    CASE 12, 6, 1
    CASE 12, 8, 1
    CASE 12, 10, 1
    CASE 12, 0, 2
    CASE 12, 1, 2
    CASE 12, 2, 2
    CASE 12, 3, 2
    CASE 12, 4, 2
    CASE 13, 0, 0
    CASE 13, 1, 0
    CASE 13, 2, 0
    CASE 13, 3, 0
    CASE 13, 4, 0
    CASE 13, 5, 0
    CASE 13, 6, 0
    CASE 13, 7, 0
    CASE 13, 8, 0
    CASE 13, 9, 0
    CASE 13, 10, 0
    CASE 13, 11, 0
    CASE 13, 0, 1
    CASE 13, 2, 1
    CASE 13, 4, 1
    CASE 13, 6, 1
    CASE 13, 8, 1
    CASE 13, 10, 1
    CASE 13, 0, 2
    CASE 13, 1, 2
    CASE 13, 2, 2
    CASE 13, 3, 2
    CASE 13, 4, 2
    CASE 13, 5, 2
    CASE 14, 0, 0
    CASE 14, 1, 0
    CASE 14, 2, 0
    CASE 14, 3, 0
    CASE 14, 4, 0
    CASE 14, 5, 0
    CASE 14, 6, 0
    CASE 14, 7, 0
    CASE 14, 8, 0
    CASE 14, 9, 0
    CASE 14, 10, 0
    CASE 14, 11, 0
    CASE 14, 12, 0
    CASE 14, 0, 1
    CASE 14, 2, 1
    CASE 14, 4, 1
    CASE 14, 6, 1
    CASE 14, 8, 1
    CASE 14, 10, 1
    CASE 14, 12, 1
    CASE 14, 0, 2
    CASE 14, 1, 2
    CASE 14, 2, 2
    CASE 14, 3, 2
    CASE 14, 4, 2
    CASE 14, 5, 2
    CASE 14, 6, 2
    CASE 15, 0, 0
    CASE 15, 1, 0
    CASE 15, 2, 0
    CASE 15, 3, 0
    CASE 15, 4, 0
    CASE 15, 5, 0
    CASE 15, 6, 0
    CASE 15, 7, 0
    CASE 15, 8, 0
    CASE 15, 9, 0
    CASE 15, 10, 0
    CASE 15, 11, 0
    CASE 15, 12, 0
    CASE 15, 13, 0
    CASE 15, 0, 1
    CASE 15, 2, 1
    CASE 15, 4, 1
    CASE 15, 6, 1
    CASE 15, 8, 1
    CASE 15, 10, 1
    CASE 15, 12, 1
    CASE 15, 0, 2
    CASE 15, 1, 2
    CASE 15, 2, 2
    CASE 15, 3, 2
    CASE 15, 4, 2
    CASE 15, 5, 2
    CASE 15, 6, 2
    CASE 15, 7, 2

    mov eax, [V_N]
    out DATA_PORT, eax
    mov al, 1
    out STATUS_PORT, al
    jmp $
fail:
    push eax
    mov eax, 0xFA11FA11
    out DATA_PORT, eax
    mov eax, [V_C]
    out DATA_PORT, eax
    mov eax, ebx
    out DATA_PORT, eax
    mov eax, ecx
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    mov eax, edi
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    jmp $
