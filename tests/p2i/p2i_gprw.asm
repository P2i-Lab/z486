; p2i_gprw.asm (P2i Lab, 2026-12-17): two writes of one register, or of its parts, that follow each other at once. A loaded value,
; a deferred shift, an ALU result and SIGMA (POP, LODS) reach the registers in different clocks of their instructions, so two
; of them may fall together: the younger one's bytes win, the older one's others stay (data_unit.sv, gprwr).
; Each sequence is one instruction (or two) that writes EAX, AX, AL or AH, then one that writes it again in whole or in part, then
; one that reads it. It runs with three NOPs behind each instruction, then as it is: every register, the flags and 80 bytes of
; memory must be the same. The rounds (table "rounds"): the operand in one double word, across two, across two lines and pages,
; in the L1 or not (1), its page absent (2: #PF, then the instruction again), under the trap flag (3).
; Port E4: each round's number; at the end the number of checks, of #PF and of traps. After a failure: the round, the sequence's
; number in it, the word found, the one expected. Status port E0: 01 pass, FF fail. +p2i_gprwr_break=1 to 3 must fail.
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODEB   equ 0x00010000
PTAB    equ 0x00001000
VAR     equ 0x00030000
V_N     equ VAR + 0x04
V_RND   equ VAR + 0x08
V_PF    equ VAR + 0x0C
V_DB    equ VAR + 0x10
V_CASE  equ VAR + 0x14
V_FL    equ VAR + 0x18                  ; the flags before the sequence
V_EDI   equ VAR + 0x1C
V_RET   equ VAR + 0x2C
REGS    equ VAR + 0x40                  ; what the sequence begins with: EAX ECX EDX EBP ESI
SAVA    equ VAR + 0x80                  ; the state behind the sequence with NOPs: PUSHAD, PUSHFD, then 80 bytes of memory
SAVB    equ VAR + 0x100                 ; and without
MEMI    equ VAR + 0x180                 ; the memory before: 80 bytes
PAGE1   equ 0x00060000                  ; two pages (frames 58h and 5Bh)
EVICT   equ 0x00068000
FMASK   equ 0x08D5

start:
    mov esp, 0x0002F000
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

%macro SEQ 4                            ; a sequence, first with NOPs, then as it is
    call set2
    push dword [V_FL]
    popfd
%rep 4
    %1
    nop
    nop
    nop
%rotate 1
%endrep
    pushfd
    pushad
    mov edi, SAVA
    call get2
    call set2
    call set3
    push dword [V_FL]
    popfd
%rep 4
    %1
%rotate 1
%endrep
    pushfd
    pushad
    mov edi, SAVB
    call get2
    call chk2
%endmacro
%macro ALL 2                            ; the first write (one or two instructions), then every second write and a reader
    SEQ {%1}, {%2}, {add eax, ecx}, {add ecx, eax}
    SEQ {%1}, {%2}, {add al, cl}, {add ecx, eax}
    SEQ {%1}, {%2}, {add ah, cl}, {add ecx, eax}
    SEQ {%1}, {%2}, {sub ax, cx}, {lea ecx, [eax + edx]}
    SEQ {%1}, {%2}, {mov ah, cl}, {add ecx, eax}
    SEQ {%1}, {%2}, {mov ax, cx}, {add ecx, eax}
    SEQ {%1}, {%2}, {xor eax, eax}, {add ecx, eax}
    SEQ {%1}, {%2}, {mov al, [edi + 5]}, {add ecx, eax}
    SEQ {%1}, {%2}, {mov ah, [edi + 6]}, {add cx, ax}
    SEQ {%1}, {%2}, {mov ax, [edi + 4]}, {add ah, al}
    SEQ {%1}, {%2}, {add eax, [edi + 8]}, {mov [edi + 12], ah}
    SEQ {%1}, {%2}, {shl ah, 1}, {add ah, cl}
    SEQ {%1}, {%2}, {inc ah}, {dec al}
    SEQ {%1}, {%2}, {sbb eax, eax}, {add al, 7}
    SEQ {%1}, {%2}, {bswap eax}, {add ecx, eax}
    SEQ {%1}, {%2}, {lea eax, [edx + ecx * 2]}, {add ecx, eax}
    SEQ {%1}, {%2}, {movzx eax, ah}, {add ecx, eax}
    SEQ {%1}, {%2}, {xchg eax, ecx}, {add ecx, eax}
    SEQ {%1}, {%2}, {setc ah}, {add ecx, eax}
%endmacro

    xor ebx, ebx                        ; EBX the round
round:
    mov eax, ebx
    out DATA_PORT, eax
    movzx edi, word [CODEB + rounds + ebx * 4]
    add edi, PAGE1
    mov [V_EDI], edi
    mov edi, REGS                       ; the registers, the memory, the flags
    mov ecx, 5
.r: call rand
    stosd
    dec ecx
    jnz .r
    mov edi, MEMI
    mov ecx, 20
.s: call rand
    stosd
    dec ecx
    jnz .s
    call rand
    and eax, FMASK
    or eax, 2
    mov [V_FL], eax
    mov dword [V_CASE], 0
    ALL {nop}, {mov eax, [edi]}
    ALL {nop}, {mov al, [edi]}
    ALL {nop}, {mov ah, [edi]}
    ALL {nop}, {mov ax, [edi]}
    ALL {nop}, {movzx eax, byte [edi]}
    ALL {nop}, {movsx ax, byte [edi + 1]}
    ALL {nop}, {add eax, [edi]}
    ALL {nop}, {add al, [edi]}
    ALL {nop}, {add ah, [edi]}
    ALL {nop}, {sub ax, [edi]}
    ALL {nop}, {shl eax, 3}
    ALL {nop}, {shl al, 1}
    ALL {nop}, {shr ah, 2}
    ALL {nop}, {ror ax, 5}
    ALL {nop}, {bswap eax}
    ALL {mov esi, edi}, {lodsd}
    ALL {mov esi, edi}, {lodsb}
    ALL {push edx}, {pop eax}
    ALL {push dx}, {pop ax}
    ALL {mov eax, [edi]}, {add al, dl}
    ALL {mov al, [edi]}, {mov ah, [edi + 1]}
    ALL {shl eax, 5}, {mov al, [edi]}
    ALL {add ah, dl}, {add al, dh}
    ALL {xchg al, ah}, {setc al}
    SEQ {push edx}, {mov eax, [edi]}, {pop eax}, {add ecx, eax}         ; SIGMA's writes behind a load, a shift
    SEQ {push edx}, {mov ah, [edi]}, {pop eax}, {add ecx, eax}
    SEQ {push dx}, {mov eax, [edi]}, {pop ax}, {add ecx, eax}
    SEQ {push edx}, {add eax, [edi]}, {pop eax}, {add ecx, eax}
    SEQ {push edx}, {shl eax, 3}, {pop eax}, {add ecx, eax}
    SEQ {push dx}, {shl eax, 3}, {pop ax}, {add ecx, eax}
    SEQ {mov esi, edi}, {mov eax, [edi + 4]}, {lodsd}, {add ecx, eax}
    SEQ {mov esi, edi}, {mov eax, [edi + 4]}, {lodsb}, {add ecx, eax}
    SEQ {mov esi, edi}, {shl eax, 5}, {lodsw}, {add ecx, eax}
    SEQ {mov [edi], esp}, {mov esp, [edi]}, {push edx}, {pop eax}       ; ESP by a load, then by a push
    SEQ {mov ebp, esp}, {push edx}, {mov esp, ebp}, {lea eax, [esp + ebp]}
    SEQ {mov ebp, esp}, {mov esp, ebp}, {push ecx}, {pop edx}
    SEQ {mov [edi], edi}, {mov esi, [edi]}, {lodsd}, {mov ecx, esi}     ; ESI by a load, then by LODS
    inc ebx
    cmp ebx, (rounde - rounds) / 4
    jb near round
    mov eax, [V_N]
    out DATA_PORT, eax
    mov eax, [V_PF]
    out DATA_PORT, eax
    mov eax, [V_DB]
    out DATA_PORT, eax
    mov al, 0x01
    out STATUS_PORT, al
    hlt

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
set3:                                   ; before the sequence without NOPs: the operand's lines out of the L1, its page absent, TF
    push eax
    push ecx
    push edx
    mov al, [CODEB + rounds + ebx * 4 + 2]
    cmp al, 1
    jb .x
    ja .p
    mov eax, EVICT                      ; five other lines of each set of the operand's 16 bytes: the L1 has four ways of 4 KB
    mov edx, edi
    and edx, 0xFF0
    add eax, edx
    mov edx, 5
.o: mov ecx, 2
.i: push dword [eax]
    add esp, 4
    add eax, 16
    dec ecx
    jnz .i
    add eax, 0x1000 - 2 * 16
    dec edx
    jnz .o
    jmp .x
.p: cmp al, 3
    je .t
    mov dword [PTAB + 0x60 * 4], 0x00058006
    mov dword [PTAB + 0x61 * 4], 0x0005B006
    mov eax, cr3
    mov cr3, eax
    jmp .x
.t: or dword [V_FL], 0x100
.x: pop edx
    pop ecx
    pop eax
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
    mov dword [edi - 24], 0             ; (PUSHAD's ESP)
    mov esi, [V_EDI]
    mov ecx, 20
    rep movsd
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
    mov eax, ebx
    out DATA_PORT, eax
    mov eax, [V_CASE]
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
vpf:                                    ; both pages present, then the instruction again
    push eax
    inc dword [V_PF]
    mov dword [PTAB + 0x60 * 4], 0x00058007
    mov dword [PTAB + 0x61 * 4], 0x0005B007
    mov eax, cr3
    mov cr3, eax
    pop eax
    add esp, 4
    iretd

align 4
rounds  dw 0x100, 0, 0x103, 0, 0x109, 1, 0xFFE, 0, 0xFFD, 2, 0x106, 3
rounde:
align 4
idtr    dw 15 * 8 - 1
        dd CODEB + idt
gdtr    dw 3 * 8 - 1
        dd CODEB + gdt
align 8
gdt     dq 0
        dw 0xFFFF, 0x0000, 0x9B01, 0x00CF
        dw 0xFFFF, 0x0000, 0x9300, 0x00CF
idt     dq 0
        dw vdb, 0x0008, 0x8E00, 0x0000
        times 12 dq 0
        dw vpf, 0x0008, 0x8E00, 0x0000
