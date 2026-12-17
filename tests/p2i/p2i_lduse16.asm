; p2i_lduse16.asm (P2i Lab): instructions in a row that hand each other whole registers or parts of them.
;
; 170 sequences of ten instructions (gen_p2i_lduse.py, seed 1) out of 133 forms (loads, operations, shifts, moves of 8, 16 and 32 bits
; with the low and the high byte registers apart, MOVZX, SBB r,r, LEA, BSWAP, MUL, SETcc, stores, operations in memory, PUSH, POP,
; string instructions...), so chosen that 1518 of the 17689 pairs of forms follow one another, the second one taking up the register
; that the first one wrote: as its operand, its address, its count, or in part. Each sequence runs spaced out (the reference), back
; to back, and with a NOP behind every other instruction, twice (the second time from the caches), and must leave the same seven
; registers, flags, stack pointer, top of the stack and memory.
; Port E4: a checksum and the number of sequences; or the sequence, the item (0-6 EAX EBX ECX EDX ESI EDI EBP, 7 flags, 8 ESP, 9 the
; top of the stack, 10 to 13 the memory) and both values. Status port E0: 01, F1 at the first difference.
BITS 16
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
VAR         equ 0xF000
STK         equ 0xFE00
CUR         equ VAR
PASS        equ VAR + 4
RETA        equ VAR + 8
SUM         equ VAR + 12
R0          equ VAR + 0x100
R1          equ VAR + 0x140

start:
    cli
    mov ax, 0x6000
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, STK
    cld
    xor edi, edi
fill1:
    mov eax, edi
    imul eax, eax, 0x9E3779B1
    mov [di], eax
    add di, 4
    cmp di, 0xe000
    jb fill1
fill2:
    mov eax, edi
    imul eax, eax, 0x25
    and eax, 0x7FFC
    or eax, 0x5A5A0000
    mov [di], eax
    add di, 4
    cmp di, 0xf000
    jb fill2
    mov dword [SUM], 0

; case 0
    mov word [CUR], T + 0
    mov byte [PASS], 2
C0:
    call setup
    nop
    jmp short $+2
    times 2 nop
    setnc dl
    nop
    jmp short $+2
    times 2 nop
    mov [bp+si], ebp
    nop
    jmp short $+2
    times 2 nop
    mul cl
    nop
    jmp short $+2
    times 2 nop
    bsr eax, eax
    nop
    jmp short $+2
    times 2 nop
    xchg ax, cx
    nop
    jmp short $+2
    times 2 nop
    movzx di, ah
    nop
    jmp short $+2
    times 2 nop
    mov dl, ah
    nop
    jmp short $+2
    times 2 nop
    or dh, 0x12
    nop
    jmp short $+2
    times 2 nop
    movzx ecx, word [0x99d6]
    nop
    jmp short $+2
    times 2 nop
    movzx ebx, word [0x1744]
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    setnc dl
    mov [bp+si], ebp
    mul cl
    bsr eax, eax
    xchg ax, cx
    movzx di, ah
    mov dl, ah
    or dh, 0x12
    movzx ecx, word [0x99d6]
    movzx ebx, word [0x1744]
    call save1
    align 16, nop
    times 13 nop
    call setup
    setnc dl
    nop
    mov [bp+si], ebp
    mul cl
    nop
    bsr eax, eax
    xchg ax, cx
    nop
    movzx di, ah
    mov dl, ah
    nop
    or dh, 0x12
    movzx ecx, word [0x99d6]
    nop
    movzx ebx, word [0x1744]
    call save1
    align 16, nop
    times 13 nop
    call setup
    setnc dl
    mov [bp+si], ebp
    nop
    mul cl
    bsr eax, eax
    nop
    xchg ax, cx
    movzx di, ah
    nop
    mov dl, ah
    or dh, 0x12
    nop
    movzx ecx, word [0x99d6]
    movzx ebx, word [0x1744]
    nop
    call save1
    dec byte [PASS]
    jnz C0
; case 1
    mov word [CUR], T + 64
    mov byte [PASS], 2
C1:
    call setup
    nop
    jmp short $+2
    times 2 nop
    neg dx
    nop
    jmp short $+2
    times 2 nop
    movsx ecx, dl
    nop
    jmp short $+2
    times 2 nop
    xadd cl, cl
    nop
    jmp short $+2
    times 2 nop
    sets ch
    nop
    jmp short $+2
    times 2 nop
    sub ch, cl
    nop
    jmp short $+2
    times 2 nop
    movzx eax, cl
    nop
    jmp short $+2
    times 2 nop
    bt cx, cx
    nop
    jmp short $+2
    times 2 nop
    mov [si+12], di
    nop
    jmp short $+2
    times 2 nop
    mov al, bl
    nop
    jmp short $+2
    times 2 nop
    lea ax, [0x3497]
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    neg dx
    movsx ecx, dl
    xadd cl, cl
    sets ch
    sub ch, cl
    movzx eax, cl
    bt cx, cx
    mov [si+12], di
    mov al, bl
    lea ax, [0x3497]
    call save1
    align 16, nop
    times 13 nop
    call setup
    neg dx
    nop
    movsx ecx, dl
    xadd cl, cl
    nop
    sets ch
    sub ch, cl
    nop
    movzx eax, cl
    bt cx, cx
    nop
    mov [si+12], di
    mov al, bl
    nop
    lea ax, [0x3497]
    call save1
    align 16, nop
    times 13 nop
    call setup
    neg dx
    movsx ecx, dl
    nop
    xadd cl, cl
    sets ch
    nop
    sub ch, cl
    movzx eax, cl
    nop
    bt cx, cx
    mov [si+12], di
    nop
    mov al, bl
    lea ax, [0x3497]
    nop
    call save1
    dec byte [PASS]
    jnz C1
; case 2
    mov word [CUR], T + 128
    mov byte [PASS], 2
C2:
    call setup
    nop
    jmp short $+2
    times 2 nop
    sbb esi, ebx
    nop
    jmp short $+2
    times 2 nop
    mov ebp, 0x5ddcb291
    nop
    jmp short $+2
    times 2 nop
    mov bp, 0x1eb0
    nop
    jmp short $+2
    times 2 nop
    das
    nop
    jmp short $+2
    times 2 nop
    mov eax, 0x4cb029f6
    nop
    jmp short $+2
    times 2 nop
    sbb cl, bh
    nop
    jmp short $+2
    times 2 nop
    mov [0x72b2], cx
    nop
    jmp short $+2
    times 2 nop
    jp short $+3
    inc bx
    nop
    jmp short $+2
    times 2 nop
    sbb dx, dx
    nop
    jmp short $+2
    times 2 nop
    add bp, cx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    sbb esi, ebx
    mov ebp, 0x5ddcb291
    mov bp, 0x1eb0
    das
    mov eax, 0x4cb029f6
    sbb cl, bh
    mov [0x72b2], cx
    jp short $+3
    inc bx
    sbb dx, dx
    add bp, cx
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb esi, ebx
    nop
    mov ebp, 0x5ddcb291
    mov bp, 0x1eb0
    nop
    das
    mov eax, 0x4cb029f6
    nop
    sbb cl, bh
    mov [0x72b2], cx
    nop
    jp short $+3
    inc bx
    sbb dx, dx
    nop
    add bp, cx
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb esi, ebx
    mov ebp, 0x5ddcb291
    nop
    mov bp, 0x1eb0
    das
    nop
    mov eax, 0x4cb029f6
    sbb cl, bh
    nop
    mov [0x72b2], cx
    jp short $+3
    inc bx
    nop
    sbb dx, dx
    add bp, cx
    nop
    call save1
    dec byte [PASS]
    jnz C2
; case 3
    mov word [CUR], T + 192
    mov byte [PASS], 2
C3:
    call setup
    nop
    jmp short $+2
    times 2 nop
    not eax
    nop
    jmp short $+2
    times 2 nop
    sbb di, si
    nop
    jmp short $+2
    times 2 nop
    and di, 0xca7b
    nop
    jmp short $+2
    times 2 nop
    inc di
    nop
    jmp short $+2
    times 2 nop
    not edi
    nop
    jmp short $+2
    times 2 nop
    xadd ah, dl
    nop
    jmp short $+2
    times 2 nop
    shrd eax, eax, 31
    nop
    jmp short $+2
    times 2 nop
    lodsb
    nop
    jmp short $+2
    times 2 nop
    adc eax, eax
    nop
    jmp short $+2
    times 2 nop
    sar eax, 2
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    not eax
    sbb di, si
    and di, 0xca7b
    inc di
    not edi
    xadd ah, dl
    shrd eax, eax, 31
    lodsb
    adc eax, eax
    sar eax, 2
    call save1
    align 16, nop
    times 13 nop
    call setup
    not eax
    nop
    sbb di, si
    and di, 0xca7b
    nop
    inc di
    not edi
    nop
    xadd ah, dl
    shrd eax, eax, 31
    nop
    lodsb
    adc eax, eax
    nop
    sar eax, 2
    call save1
    align 16, nop
    times 13 nop
    call setup
    not eax
    sbb di, si
    nop
    and di, 0xca7b
    inc di
    nop
    not edi
    xadd ah, dl
    nop
    shrd eax, eax, 31
    lodsb
    nop
    adc eax, eax
    sar eax, 2
    nop
    call save1
    dec byte [PASS]
    jnz C3
; case 4
    mov word [CUR], T + 256
    mov byte [PASS], 2
C4:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov [bp+di+93], dx
    nop
    jmp short $+2
    times 2 nop
    shr ax, 3
    nop
    jmp short $+2
    times 2 nop
    setnc dl
    nop
    jmp short $+2
    times 2 nop
    inc edx
    nop
    jmp short $+2
    times 2 nop
    add dh, 0x7f
    nop
    jmp short $+2
    times 2 nop
    sar dx, cl
    nop
    jmp short $+2
    times 2 nop
    xchg edx, edx
    nop
    jmp short $+2
    times 2 nop
    mov bx, dx
    nop
    jmp short $+2
    times 2 nop
    lodsb
    nop
    jmp short $+2
    times 2 nop
    xchg ax, dx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov [bp+di+93], dx
    shr ax, 3
    setnc dl
    inc edx
    add dh, 0x7f
    sar dx, cl
    xchg edx, edx
    mov bx, dx
    lodsb
    xchg ax, dx
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [bp+di+93], dx
    nop
    shr ax, 3
    setnc dl
    nop
    inc edx
    add dh, 0x7f
    nop
    sar dx, cl
    xchg edx, edx
    nop
    mov bx, dx
    lodsb
    nop
    xchg ax, dx
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [bp+di+93], dx
    shr ax, 3
    nop
    setnc dl
    inc edx
    nop
    add dh, 0x7f
    sar dx, cl
    nop
    xchg edx, edx
    mov bx, dx
    nop
    lodsb
    xchg ax, dx
    nop
    call save1
    dec byte [PASS]
    jnz C4
; case 5
    mov word [CUR], T + 320
    mov byte [PASS], 2
C5:
    call setup
    nop
    jmp short $+2
    times 2 nop
    ror byte [si], 4
    nop
    jmp short $+2
    times 2 nop
    cmpxchg al, al
    nop
    jmp short $+2
    times 2 nop
    aas
    nop
    jmp short $+2
    times 2 nop
    mov ah, dh
    nop
    jmp short $+2
    times 2 nop
    shl eax, cl
    nop
    jmp short $+2
    times 2 nop
    not eax
    nop
    jmp short $+2
    times 2 nop
    rcr dx, cl
    nop
    jmp short $+2
    times 2 nop
    xor dh, 0xac
    nop
    jmp short $+2
    times 2 nop
    movzx esi, byte [bx+di]
    nop
    jmp short $+2
    times 2 nop
    movsd
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    ror byte [si], 4
    cmpxchg al, al
    aas
    mov ah, dh
    shl eax, cl
    not eax
    rcr dx, cl
    xor dh, 0xac
    movzx esi, byte [bx+di]
    movsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    ror byte [si], 4
    nop
    cmpxchg al, al
    aas
    nop
    mov ah, dh
    shl eax, cl
    nop
    not eax
    rcr dx, cl
    nop
    xor dh, 0xac
    movzx esi, byte [bx+di]
    nop
    movsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    ror byte [si], 4
    cmpxchg al, al
    nop
    aas
    mov ah, dh
    nop
    shl eax, cl
    not eax
    nop
    rcr dx, cl
    xor dh, 0xac
    nop
    movzx esi, byte [bx+di]
    movsd
    nop
    call save1
    dec byte [PASS]
    jnz C5
; case 6
    mov word [CUR], T + 384
    mov byte [PASS], 2
C6:
    call setup
    nop
    jmp short $+2
    times 2 nop
    bts ebx, ebp
    nop
    jmp short $+2
    times 2 nop
    cmp [bx], esi
    nop
    jmp short $+2
    times 2 nop
    imul ebx, ebx
    nop
    jmp short $+2
    times 2 nop
    xchg bl, [bx]
    nop
    jmp short $+2
    times 2 nop
    not ebx
    nop
    jmp short $+2
    times 2 nop
    sar bh, cl
    nop
    jmp short $+2
    times 2 nop
    movzx ebx, word [bx+di]
    nop
    jmp short $+2
    times 2 nop
    rol bl, 8
    nop
    jmp short $+2
    times 2 nop
    mov bl, [bp+si+73]
    nop
    jmp short $+2
    times 2 nop
    sahf
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    bts ebx, ebp
    cmp [bx], esi
    imul ebx, ebx
    xchg bl, [bx]
    not ebx
    sar bh, cl
    movzx ebx, word [bx+di]
    rol bl, 8
    mov bl, [bp+si+73]
    sahf
    call save1
    align 16, nop
    times 13 nop
    call setup
    bts ebx, ebp
    nop
    cmp [bx], esi
    imul ebx, ebx
    nop
    xchg bl, [bx]
    not ebx
    nop
    sar bh, cl
    movzx ebx, word [bx+di]
    nop
    rol bl, 8
    mov bl, [bp+si+73]
    nop
    sahf
    call save1
    align 16, nop
    times 13 nop
    call setup
    bts ebx, ebp
    cmp [bx], esi
    nop
    imul ebx, ebx
    xchg bl, [bx]
    nop
    not ebx
    sar bh, cl
    nop
    movzx ebx, word [bx+di]
    rol bl, 8
    nop
    mov bl, [bp+si+73]
    sahf
    nop
    call save1
    dec byte [PASS]
    jnz C6
; case 7
    mov word [CUR], T + 448
    mov byte [PASS], 2
C7:
    call setup
    nop
    jmp short $+2
    times 2 nop
    imul eax, esi
    nop
    jmp short $+2
    times 2 nop
    sub [0x89a], bx
    nop
    jmp short $+2
    times 2 nop
    movzx edx, word [0x603e]
    nop
    jmp short $+2
    times 2 nop
    shr ax, 3
    nop
    jmp short $+2
    times 2 nop
    sbb dh, dh
    nop
    jmp short $+2
    times 2 nop
    dec dh
    nop
    jmp short $+2
    times 2 nop
    mov eax, 0xf675cdf0
    nop
    jmp short $+2
    times 2 nop
    dec eax
    nop
    jmp short $+2
    times 2 nop
    lodsb
    nop
    jmp short $+2
    times 2 nop
    sbb ah, ah
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    imul eax, esi
    sub [0x89a], bx
    movzx edx, word [0x603e]
    shr ax, 3
    sbb dh, dh
    dec dh
    mov eax, 0xf675cdf0
    dec eax
    lodsb
    sbb ah, ah
    call save1
    align 16, nop
    times 13 nop
    call setup
    imul eax, esi
    nop
    sub [0x89a], bx
    movzx edx, word [0x603e]
    nop
    shr ax, 3
    sbb dh, dh
    nop
    dec dh
    mov eax, 0xf675cdf0
    nop
    dec eax
    lodsb
    nop
    sbb ah, ah
    call save1
    align 16, nop
    times 13 nop
    call setup
    imul eax, esi
    sub [0x89a], bx
    nop
    movzx edx, word [0x603e]
    shr ax, 3
    nop
    sbb dh, dh
    dec dh
    nop
    mov eax, 0xf675cdf0
    dec eax
    nop
    lodsb
    sbb ah, ah
    nop
    call save1
    dec byte [PASS]
    jnz C7
; case 8
    mov word [CUR], T + 512
    mov byte [PASS], 2
C8:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xadd esi, edx
    nop
    jmp short $+2
    times 2 nop
    mov dword [bp+si], 0xe92cddb7
    nop
    jmp short $+2
    times 2 nop
    xchg bl, bl
    nop
    jmp short $+2
    times 2 nop
    or si, bx
    nop
    jmp short $+2
    times 2 nop
    stosb
    nop
    jmp short $+2
    times 2 nop
    bsf eax, edi
    nop
    jmp short $+2
    times 2 nop
    mov al, [bp]
    nop
    jmp short $+2
    times 2 nop
    aam 91
    nop
    jmp short $+2
    times 2 nop
    setl bh
    nop
    jmp short $+2
    times 2 nop
    shl ebx, cl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xadd esi, edx
    mov dword [bp+si], 0xe92cddb7
    xchg bl, bl
    or si, bx
    stosb
    bsf eax, edi
    mov al, [bp]
    aam 91
    setl bh
    shl ebx, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    xadd esi, edx
    nop
    mov dword [bp+si], 0xe92cddb7
    xchg bl, bl
    nop
    or si, bx
    stosb
    nop
    bsf eax, edi
    mov al, [bp]
    nop
    aam 91
    setl bh
    nop
    shl ebx, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    xadd esi, edx
    mov dword [bp+si], 0xe92cddb7
    nop
    xchg bl, bl
    or si, bx
    nop
    stosb
    bsf eax, edi
    nop
    mov al, [bp]
    aam 91
    nop
    setl bh
    shl ebx, cl
    nop
    call save1
    dec byte [PASS]
    jnz C8
; case 9
    mov word [CUR], T + 576
    mov byte [PASS], 2
C9:
    call setup
    nop
    jmp short $+2
    times 2 nop
    sbb ax, ax
    nop
    jmp short $+2
    times 2 nop
    aam 8
    nop
    jmp short $+2
    times 2 nop
    inc ah
    nop
    jmp short $+2
    times 2 nop
    shl eax, 1
    nop
    jmp short $+2
    times 2 nop
    mul ax
    nop
    jmp short $+2
    times 2 nop
    sets dh
    nop
    jmp short $+2
    times 2 nop
    mov dh, [si-78]
    nop
    jmp short $+2
    times 2 nop
    neg edx
    nop
    jmp short $+2
    times 2 nop
    bswap edx
    nop
    jmp short $+2
    times 2 nop
    sbb dl, dl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    sbb ax, ax
    aam 8
    inc ah
    shl eax, 1
    mul ax
    sets dh
    mov dh, [si-78]
    neg edx
    bswap edx
    sbb dl, dl
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb ax, ax
    nop
    aam 8
    inc ah
    nop
    shl eax, 1
    mul ax
    nop
    sets dh
    mov dh, [si-78]
    nop
    neg edx
    bswap edx
    nop
    sbb dl, dl
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb ax, ax
    aam 8
    nop
    inc ah
    shl eax, 1
    nop
    mul ax
    sets dh
    nop
    mov dh, [si-78]
    neg edx
    nop
    bswap edx
    sbb dl, dl
    nop
    call save1
    dec byte [PASS]
    jnz C9
; case 10
    mov word [CUR], T + 640
    mov byte [PASS], 2
C10:
    call setup
    nop
    jmp short $+2
    times 2 nop
    rcr dx, cl
    nop
    jmp short $+2
    times 2 nop
    daa
    nop
    jmp short $+2
    times 2 nop
    mul bx
    nop
    jmp short $+2
    times 2 nop
    mov ah, ah
    nop
    jmp short $+2
    times 2 nop
    mul eax
    nop
    jmp short $+2
    times 2 nop
    dec eax
    nop
    jmp short $+2
    times 2 nop
    bswap eax
    nop
    jmp short $+2
    times 2 nop
    movzx edx, ax
    nop
    jmp short $+2
    times 2 nop
    movsx esi, dl
    nop
    jmp short $+2
    times 2 nop
    sbb dl, dl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    rcr dx, cl
    daa
    mul bx
    mov ah, ah
    mul eax
    dec eax
    bswap eax
    movzx edx, ax
    movsx esi, dl
    sbb dl, dl
    call save1
    align 16, nop
    times 13 nop
    call setup
    rcr dx, cl
    nop
    daa
    mul bx
    nop
    mov ah, ah
    mul eax
    nop
    dec eax
    bswap eax
    nop
    movzx edx, ax
    movsx esi, dl
    nop
    sbb dl, dl
    call save1
    align 16, nop
    times 13 nop
    call setup
    rcr dx, cl
    daa
    nop
    mul bx
    mov ah, ah
    nop
    mul eax
    dec eax
    nop
    bswap eax
    movzx edx, ax
    nop
    movsx esi, dl
    sbb dl, dl
    nop
    call save1
    dec byte [PASS]
    jnz C10
; case 11
    mov word [CUR], T + 704
    mov byte [PASS], 2
C11:
    call setup
    nop
    jmp short $+2
    times 2 nop
    add cl, dl
    nop
    jmp short $+2
    times 2 nop
    add bl, ah
    nop
    jmp short $+2
    times 2 nop
    sbb bl, ah
    nop
    jmp short $+2
    times 2 nop
    movsx bp, bh
    nop
    jmp short $+2
    times 2 nop
    sahf
    nop
    jmp short $+2
    times 2 nop
    lea bx, [bx+si]
    nop
    jmp short $+2
    times 2 nop
    stosd
    nop
    jmp short $+2
    times 2 nop
    sbb dx, di
    nop
    jmp short $+2
    times 2 nop
    xor dh, dh
    nop
    jmp short $+2
    times 2 nop
    dec dl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    add cl, dl
    add bl, ah
    sbb bl, ah
    movsx bp, bh
    sahf
    lea bx, [bx+si]
    stosd
    sbb dx, di
    xor dh, dh
    dec dl
    call save1
    align 16, nop
    times 13 nop
    call setup
    add cl, dl
    nop
    add bl, ah
    sbb bl, ah
    nop
    movsx bp, bh
    sahf
    nop
    lea bx, [bx+si]
    stosd
    nop
    sbb dx, di
    xor dh, dh
    nop
    dec dl
    call save1
    align 16, nop
    times 13 nop
    call setup
    add cl, dl
    add bl, ah
    nop
    sbb bl, ah
    movsx bp, bh
    nop
    sahf
    lea bx, [bx+si]
    nop
    stosd
    sbb dx, di
    nop
    xor dh, dh
    dec dl
    nop
    call save1
    dec byte [PASS]
    jnz C11
; case 12
    mov word [CUR], T + 768
    mov byte [PASS], 2
C12:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xchg ebp, [bp+di]
    nop
    jmp short $+2
    times 2 nop
    mul al
    nop
    jmp short $+2
    times 2 nop
    movsd
    nop
    jmp short $+2
    times 2 nop
    xadd ax, si
    nop
    jmp short $+2
    times 2 nop
    xadd eax, eax
    nop
    jmp short $+2
    times 2 nop
    sahf
    nop
    jmp short $+2
    times 2 nop
    bswap eax
    nop
    jmp short $+2
    times 2 nop
    rcl ax, 3
    nop
    jmp short $+2
    times 2 nop
    rcl ax, 3
    nop
    jmp short $+2
    times 2 nop
    and bl, al
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xchg ebp, [bp+di]
    mul al
    movsd
    xadd ax, si
    xadd eax, eax
    sahf
    bswap eax
    rcl ax, 3
    rcl ax, 3
    and bl, al
    call save1
    align 16, nop
    times 13 nop
    call setup
    xchg ebp, [bp+di]
    nop
    mul al
    movsd
    nop
    xadd ax, si
    xadd eax, eax
    nop
    sahf
    bswap eax
    nop
    rcl ax, 3
    rcl ax, 3
    nop
    and bl, al
    call save1
    align 16, nop
    times 13 nop
    call setup
    xchg ebp, [bp+di]
    mul al
    nop
    movsd
    xadd ax, si
    nop
    xadd eax, eax
    sahf
    nop
    bswap eax
    rcl ax, 3
    nop
    rcl ax, 3
    and bl, al
    nop
    call save1
    dec byte [PASS]
    jnz C12
; case 13
    mov word [CUR], T + 832
    mov byte [PASS], 2
C13:
    call setup
    nop
    jmp short $+2
    times 2 nop
    bts ebx, ecx
    nop
    jmp short $+2
    times 2 nop
    xadd bh, bl
    nop
    jmp short $+2
    times 2 nop
    rol ebx, cl
    nop
    jmp short $+2
    times 2 nop
    shl dl, cl
    nop
    jmp short $+2
    times 2 nop
    xadd ch, bl
    nop
    jmp short $+2
    times 2 nop
    rol dh, cl
    nop
    jmp short $+2
    times 2 nop
    salc
    nop
    jmp short $+2
    times 2 nop
    mov [bp+si+0xa603], edi
    nop
    jmp short $+2
    times 2 nop
    mov [bp+di+0x2936], dl
    nop
    jmp short $+2
    times 2 nop
    sbb eax, eax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    bts ebx, ecx
    xadd bh, bl
    rol ebx, cl
    shl dl, cl
    xadd ch, bl
    rol dh, cl
    salc
    mov [bp+si+0xa603], edi
    mov [bp+di+0x2936], dl
    sbb eax, eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    bts ebx, ecx
    nop
    xadd bh, bl
    rol ebx, cl
    nop
    shl dl, cl
    xadd ch, bl
    nop
    rol dh, cl
    salc
    nop
    mov [bp+si+0xa603], edi
    mov [bp+di+0x2936], dl
    nop
    sbb eax, eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    bts ebx, ecx
    xadd bh, bl
    nop
    rol ebx, cl
    shl dl, cl
    nop
    xadd ch, bl
    rol dh, cl
    nop
    salc
    mov [bp+si+0xa603], edi
    nop
    mov [bp+di+0x2936], dl
    sbb eax, eax
    nop
    call save1
    dec byte [PASS]
    jnz C13
; case 14
    mov word [CUR], T + 896
    mov byte [PASS], 2
C14:
    call setup
    nop
    jmp short $+2
    times 2 nop
    imul ebp, edx
    nop
    jmp short $+2
    times 2 nop
    neg ebx
    nop
    jmp short $+2
    times 2 nop
    cmpxchg bx, bx
    nop
    jmp short $+2
    times 2 nop
    rcr bl, cl
    nop
    jmp short $+2
    times 2 nop
    mov bh, bl
    nop
    jmp short $+2
    times 2 nop
    bts ebx, ebx
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    xadd al, ah
    nop
    jmp short $+2
    times 2 nop
    mov [bp+di], ax
    nop
    jmp short $+2
    times 2 nop
    xadd cl, dh
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    imul ebp, edx
    neg ebx
    cmpxchg bx, bx
    rcr bl, cl
    mov bh, bl
    bts ebx, ebx
    lodsd
    xadd al, ah
    mov [bp+di], ax
    xadd cl, dh
    call save1
    align 16, nop
    times 13 nop
    call setup
    imul ebp, edx
    nop
    neg ebx
    cmpxchg bx, bx
    nop
    rcr bl, cl
    mov bh, bl
    nop
    bts ebx, ebx
    lodsd
    nop
    xadd al, ah
    mov [bp+di], ax
    nop
    xadd cl, dh
    call save1
    align 16, nop
    times 13 nop
    call setup
    imul ebp, edx
    neg ebx
    nop
    cmpxchg bx, bx
    rcr bl, cl
    nop
    mov bh, bl
    bts ebx, ebx
    nop
    lodsd
    xadd al, ah
    nop
    mov [bp+di], ax
    xadd cl, dh
    nop
    call save1
    dec byte [PASS]
    jnz C14
; case 15
    mov word [CUR], T + 960
    mov byte [PASS], 2
C15:
    call setup
    nop
    jmp short $+2
    times 2 nop
    adc ebx, eax
    nop
    jmp short $+2
    times 2 nop
    mov [0x9007], edx
    nop
    jmp short $+2
    times 2 nop
    mov word [bx+si-15], 0xbbd6
    nop
    jmp short $+2
    times 2 nop
    sbb dh, [0x4305]
    nop
    jmp short $+2
    times 2 nop
    sbb si, dx
    nop
    jmp short $+2
    times 2 nop
    neg bl
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    add ecx, eax
    nop
    jmp short $+2
    times 2 nop
    shr ax, cl
    nop
    jmp short $+2
    times 2 nop
    shrd eax, eax, cl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    adc ebx, eax
    mov [0x9007], edx
    mov word [bx+si-15], 0xbbd6
    sbb dh, [0x4305]
    sbb si, dx
    neg bl
    lodsd
    add ecx, eax
    shr ax, cl
    shrd eax, eax, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    adc ebx, eax
    nop
    mov [0x9007], edx
    mov word [bx+si-15], 0xbbd6
    nop
    sbb dh, [0x4305]
    sbb si, dx
    nop
    neg bl
    lodsd
    nop
    add ecx, eax
    shr ax, cl
    nop
    shrd eax, eax, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    adc ebx, eax
    mov [0x9007], edx
    nop
    mov word [bx+si-15], 0xbbd6
    sbb dh, [0x4305]
    nop
    sbb si, dx
    neg bl
    nop
    lodsd
    add ecx, eax
    nop
    shr ax, cl
    shrd eax, eax, cl
    nop
    call save1
    dec byte [PASS]
    jnz C15
; case 16
    mov word [CUR], T + 1024
    mov byte [PASS], 2
C16:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xor cx, 0x51
    nop
    jmp short $+2
    times 2 nop
    pop cx
    nop
    jmp short $+2
    times 2 nop
    add bh, ch
    nop
    jmp short $+2
    times 2 nop
    xor bx, bx
    nop
    jmp short $+2
    times 2 nop
    stosd
    nop
    jmp short $+2
    times 2 nop
    mov cl, [bx+di+105]
    nop
    jmp short $+2
    times 2 nop
    xadd cl, al
    nop
    jmp short $+2
    times 2 nop
    mov eax, [0x270c]
    nop
    jmp short $+2
    times 2 nop
    dec ax
    nop
    jmp short $+2
    times 2 nop
    mov [bx+di-71], eax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xor cx, 0x51
    pop cx
    add bh, ch
    xor bx, bx
    stosd
    mov cl, [bx+di+105]
    xadd cl, al
    mov eax, [0x270c]
    dec ax
    mov [bx+di-71], eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    xor cx, 0x51
    nop
    pop cx
    add bh, ch
    nop
    xor bx, bx
    stosd
    nop
    mov cl, [bx+di+105]
    xadd cl, al
    nop
    mov eax, [0x270c]
    dec ax
    nop
    mov [bx+di-71], eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    xor cx, 0x51
    pop cx
    nop
    add bh, ch
    xor bx, bx
    nop
    stosd
    mov cl, [bx+di+105]
    nop
    xadd cl, al
    mov eax, [0x270c]
    nop
    dec ax
    mov [bx+di-71], eax
    nop
    call save1
    dec byte [PASS]
    jnz C16
; case 17
    mov word [CUR], T + 1088
    mov byte [PASS], 2
C17:
    call setup
    nop
    jmp short $+2
    times 2 nop
    lahf
    nop
    jmp short $+2
    times 2 nop
    mov al, 0x79
    nop
    jmp short $+2
    times 2 nop
    bsr eax, eax
    nop
    jmp short $+2
    times 2 nop
    mov edi, eax
    nop
    jmp short $+2
    times 2 nop
    xadd eax, eax
    nop
    jmp short $+2
    times 2 nop
    cmp ax, [bx]
    nop
    jmp short $+2
    times 2 nop
    movzx cx, al
    nop
    jmp short $+2
    times 2 nop
    xchg cl, bl
    nop
    jmp short $+2
    times 2 nop
    sbb ch, dl
    nop
    jmp short $+2
    times 2 nop
    lodsb
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    lahf
    mov al, 0x79
    bsr eax, eax
    mov edi, eax
    xadd eax, eax
    cmp ax, [bx]
    movzx cx, al
    xchg cl, bl
    sbb ch, dl
    lodsb
    call save1
    align 16, nop
    times 13 nop
    call setup
    lahf
    nop
    mov al, 0x79
    bsr eax, eax
    nop
    mov edi, eax
    xadd eax, eax
    nop
    cmp ax, [bx]
    movzx cx, al
    nop
    xchg cl, bl
    sbb ch, dl
    nop
    lodsb
    call save1
    align 16, nop
    times 13 nop
    call setup
    lahf
    mov al, 0x79
    nop
    bsr eax, eax
    mov edi, eax
    nop
    xadd eax, eax
    cmp ax, [bx]
    nop
    movzx cx, al
    xchg cl, bl
    nop
    sbb ch, dl
    lodsb
    nop
    call save1
    dec byte [PASS]
    jnz C17
; case 18
    mov word [CUR], T + 1152
    mov byte [PASS], 2
C18:
    call setup
    nop
    jmp short $+2
    times 2 nop
    ror cx, 3
    nop
    jmp short $+2
    times 2 nop
    setbe al
    nop
    jmp short $+2
    times 2 nop
    shld eax, ebx, 8
    nop
    jmp short $+2
    times 2 nop
    push ax
    nop
    jmp short $+2
    times 2 nop
    sbb al, al
    nop
    jmp short $+2
    times 2 nop
    adc eax, 0x7f
    nop
    jmp short $+2
    times 2 nop
    imul ax, ax
    nop
    jmp short $+2
    times 2 nop
    lodsb
    nop
    jmp short $+2
    times 2 nop
    sar ax, 22
    nop
    jmp short $+2
    times 2 nop
    rol al, cl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    ror cx, 3
    setbe al
    shld eax, ebx, 8
    push ax
    sbb al, al
    adc eax, 0x7f
    imul ax, ax
    lodsb
    sar ax, 22
    rol al, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    ror cx, 3
    nop
    setbe al
    shld eax, ebx, 8
    nop
    push ax
    sbb al, al
    nop
    adc eax, 0x7f
    imul ax, ax
    nop
    lodsb
    sar ax, 22
    nop
    rol al, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    ror cx, 3
    setbe al
    nop
    shld eax, ebx, 8
    push ax
    nop
    sbb al, al
    adc eax, 0x7f
    nop
    imul ax, ax
    lodsb
    nop
    sar ax, 22
    rol al, cl
    nop
    call save1
    dec byte [PASS]
    jnz C18
; case 19
    mov word [CUR], T + 1216
    mov byte [PASS], 2
C19:
    call setup
    nop
    jmp short $+2
    times 2 nop
    movzx ebx, byte [0x9230]
    nop
    jmp short $+2
    times 2 nop
    clc
    nop
    jmp short $+2
    times 2 nop
    neg bx
    nop
    jmp short $+2
    times 2 nop
    and word [bx+0x1ace], 0x1a
    nop
    jmp short $+2
    times 2 nop
    mov bl, [0x211b]
    nop
    jmp short $+2
    times 2 nop
    aad 6
    nop
    jmp short $+2
    times 2 nop
    not eax
    nop
    jmp short $+2
    times 2 nop
    stc
    nop
    jmp short $+2
    times 2 nop
    btc bx, ax
    nop
    jmp short $+2
    times 2 nop
    dec ebx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    movzx ebx, byte [0x9230]
    clc
    neg bx
    and word [bx+0x1ace], 0x1a
    mov bl, [0x211b]
    aad 6
    not eax
    stc
    btc bx, ax
    dec ebx
    call save1
    align 16, nop
    times 13 nop
    call setup
    movzx ebx, byte [0x9230]
    nop
    clc
    neg bx
    nop
    and word [bx+0x1ace], 0x1a
    mov bl, [0x211b]
    nop
    aad 6
    not eax
    nop
    stc
    btc bx, ax
    nop
    dec ebx
    call save1
    align 16, nop
    times 13 nop
    call setup
    movzx ebx, byte [0x9230]
    clc
    nop
    neg bx
    and word [bx+0x1ace], 0x1a
    nop
    mov bl, [0x211b]
    aad 6
    nop
    not eax
    stc
    nop
    btc bx, ax
    dec ebx
    nop
    call save1
    dec byte [PASS]
    jnz C19
; case 20
    mov word [CUR], T + 1280
    mov byte [PASS], 2
C20:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xor ch, ah
    nop
    jmp short $+2
    times 2 nop
    mov edx, [0xb7ec]
    nop
    jmp short $+2
    times 2 nop
    add ecx, 0x51
    nop
    jmp short $+2
    times 2 nop
    neg cx
    nop
    jmp short $+2
    times 2 nop
    stosb
    nop
    jmp short $+2
    times 2 nop
    shr bh, 2
    nop
    jmp short $+2
    times 2 nop
    xchg ebx, [bx+si]
    nop
    jmp short $+2
    times 2 nop
    sbb bh, bh
    nop
    jmp short $+2
    times 2 nop
    rol bl, 3
    nop
    jmp short $+2
    times 2 nop
    mov bx, bp
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xor ch, ah
    mov edx, [0xb7ec]
    add ecx, 0x51
    neg cx
    stosb
    shr bh, 2
    xchg ebx, [bx+si]
    sbb bh, bh
    rol bl, 3
    mov bx, bp
    call save1
    align 16, nop
    times 13 nop
    call setup
    xor ch, ah
    nop
    mov edx, [0xb7ec]
    add ecx, 0x51
    nop
    neg cx
    stosb
    nop
    shr bh, 2
    xchg ebx, [bx+si]
    nop
    sbb bh, bh
    rol bl, 3
    nop
    mov bx, bp
    call save1
    align 16, nop
    times 13 nop
    call setup
    xor ch, ah
    mov edx, [0xb7ec]
    nop
    add ecx, 0x51
    neg cx
    nop
    stosb
    shr bh, 2
    nop
    xchg ebx, [bx+si]
    sbb bh, bh
    nop
    rol bl, 3
    mov bx, bp
    nop
    call save1
    dec byte [PASS]
    jnz C20
; case 21
    mov word [CUR], T + 1344
    mov byte [PASS], 2
C21:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xadd cl, al
    nop
    jmp short $+2
    times 2 nop
    mov ebx, 0xe88c7305
    nop
    jmp short $+2
    times 2 nop
    shrd ecx, ebx, 17
    nop
    jmp short $+2
    times 2 nop
    xadd ecx, ecx
    nop
    jmp short $+2
    times 2 nop
    setz cl
    nop
    jmp short $+2
    times 2 nop
    not ch
    nop
    jmp short $+2
    times 2 nop
    lodsb
    nop
    jmp short $+2
    times 2 nop
    mov eax, [bp+di]
    nop
    jmp short $+2
    times 2 nop
    mov [di-44], eax
    nop
    jmp short $+2
    times 2 nop
    movsd
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xadd cl, al
    mov ebx, 0xe88c7305
    shrd ecx, ebx, 17
    xadd ecx, ecx
    setz cl
    not ch
    lodsb
    mov eax, [bp+di]
    mov [di-44], eax
    movsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    xadd cl, al
    nop
    mov ebx, 0xe88c7305
    shrd ecx, ebx, 17
    nop
    xadd ecx, ecx
    setz cl
    nop
    not ch
    lodsb
    nop
    mov eax, [bp+di]
    mov [di-44], eax
    nop
    movsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    xadd cl, al
    mov ebx, 0xe88c7305
    nop
    shrd ecx, ebx, 17
    xadd ecx, ecx
    nop
    setz cl
    not ch
    nop
    lodsb
    mov eax, [bp+di]
    nop
    mov [di-44], eax
    movsd
    nop
    call save1
    dec byte [PASS]
    jnz C21
; case 22
    mov word [CUR], T + 1408
    mov byte [PASS], 2
C22:
    call setup
    nop
    jmp short $+2
    times 2 nop
    clc
    nop
    jmp short $+2
    times 2 nop
    lodsb
    nop
    jmp short $+2
    times 2 nop
    dec ch
    nop
    jmp short $+2
    times 2 nop
    not ah
    nop
    jmp short $+2
    times 2 nop
    btr cx, dx
    nop
    jmp short $+2
    times 2 nop
    salc
    nop
    jmp short $+2
    times 2 nop
    neg eax
    nop
    jmp short $+2
    times 2 nop
    mov bl, al
    nop
    jmp short $+2
    times 2 nop
    mov bl, [bx]
    nop
    jmp short $+2
    times 2 nop
    xadd bx, ax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    clc
    lodsb
    dec ch
    not ah
    btr cx, dx
    salc
    neg eax
    mov bl, al
    mov bl, [bx]
    xadd bx, ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    clc
    nop
    lodsb
    dec ch
    nop
    not ah
    btr cx, dx
    nop
    salc
    neg eax
    nop
    mov bl, al
    mov bl, [bx]
    nop
    xadd bx, ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    clc
    lodsb
    nop
    dec ch
    not ah
    nop
    btr cx, dx
    salc
    nop
    neg eax
    mov bl, al
    nop
    mov bl, [bx]
    xadd bx, ax
    nop
    call save1
    dec byte [PASS]
    jnz C22
; case 23
    mov word [CUR], T + 1472
    mov byte [PASS], 2
C23:
    call setup
    nop
    jmp short $+2
    times 2 nop
    shr dx, cl
    nop
    jmp short $+2
    times 2 nop
    cmpxchg di, si
    nop
    jmp short $+2
    times 2 nop
    or ah, ah
    nop
    jmp short $+2
    times 2 nop
    bt ebx, eax
    nop
    jmp short $+2
    times 2 nop
    bsf esi, ebx
    nop
    jmp short $+2
    times 2 nop
    mov [bx], ebx
    nop
    jmp short $+2
    times 2 nop
    inc dl
    nop
    jmp short $+2
    times 2 nop
    mov dh, 0x6a
    nop
    jmp short $+2
    times 2 nop
    mov edx, 0xbdbb954c
    nop
    jmp short $+2
    times 2 nop
    mov dx, 0x222a
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    shr dx, cl
    cmpxchg di, si
    or ah, ah
    bt ebx, eax
    bsf esi, ebx
    mov [bx], ebx
    inc dl
    mov dh, 0x6a
    mov edx, 0xbdbb954c
    mov dx, 0x222a
    call save1
    align 16, nop
    times 13 nop
    call setup
    shr dx, cl
    nop
    cmpxchg di, si
    or ah, ah
    nop
    bt ebx, eax
    bsf esi, ebx
    nop
    mov [bx], ebx
    inc dl
    nop
    mov dh, 0x6a
    mov edx, 0xbdbb954c
    nop
    mov dx, 0x222a
    call save1
    align 16, nop
    times 13 nop
    call setup
    shr dx, cl
    cmpxchg di, si
    nop
    or ah, ah
    bt ebx, eax
    nop
    bsf esi, ebx
    mov [bx], ebx
    nop
    inc dl
    mov dh, 0x6a
    nop
    mov edx, 0xbdbb954c
    mov dx, 0x222a
    nop
    call save1
    dec byte [PASS]
    jnz C23
; case 24
    mov word [CUR], T + 1536
    mov byte [PASS], 2
C24:
    call setup
    nop
    jmp short $+2
    times 2 nop
    sbb bh, bh
    nop
    jmp short $+2
    times 2 nop
    cmpxchg edx, ebx
    nop
    jmp short $+2
    times 2 nop
    lea di, [0x72f9]
    nop
    jmp short $+2
    times 2 nop
    push word [di]
    nop
    jmp short $+2
    times 2 nop
    movzx edi, word [di]
    nop
    jmp short $+2
    times 2 nop
    cmpxchg edi, ecx
    nop
    jmp short $+2
    times 2 nop
    mov [di+0x9e5f], eax
    nop
    jmp short $+2
    times 2 nop
    mov di, [0x521b]
    nop
    jmp short $+2
    times 2 nop
    shl dword [bp+di+0xaf5f], 1
    nop
    jmp short $+2
    times 2 nop
    imul edi
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    sbb bh, bh
    cmpxchg edx, ebx
    lea di, [0x72f9]
    push word [di]
    movzx edi, word [di]
    cmpxchg edi, ecx
    mov [di+0x9e5f], eax
    mov di, [0x521b]
    shl dword [bp+di+0xaf5f], 1
    imul edi
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb bh, bh
    nop
    cmpxchg edx, ebx
    lea di, [0x72f9]
    nop
    push word [di]
    movzx edi, word [di]
    nop
    cmpxchg edi, ecx
    mov [di+0x9e5f], eax
    nop
    mov di, [0x521b]
    shl dword [bp+di+0xaf5f], 1
    nop
    imul edi
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb bh, bh
    cmpxchg edx, ebx
    nop
    lea di, [0x72f9]
    push word [di]
    nop
    movzx edi, word [di]
    cmpxchg edi, ecx
    nop
    mov [di+0x9e5f], eax
    mov di, [0x521b]
    nop
    shl dword [bp+di+0xaf5f], 1
    imul edi
    nop
    call save1
    dec byte [PASS]
    jnz C24
; case 25
    mov word [CUR], T + 1600
    mov byte [PASS], 2
C25:
    call setup
    nop
    jmp short $+2
    times 2 nop
    movsd
    nop
    jmp short $+2
    times 2 nop
    rcr bp, cl
    nop
    jmp short $+2
    times 2 nop
    cmpxchg bp, si
    nop
    jmp short $+2
    times 2 nop
    sbb ah, [0xefc1]
    nop
    jmp short $+2
    times 2 nop
    imul si, ax
    nop
    jmp short $+2
    times 2 nop
    adc si, si
    nop
    jmp short $+2
    times 2 nop
    mov esi, 0x379d62f9
    nop
    jmp short $+2
    times 2 nop
    sbb esi, 0x15
    nop
    jmp short $+2
    times 2 nop
    not esi
    nop
    jmp short $+2
    times 2 nop
    neg si
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    movsd
    rcr bp, cl
    cmpxchg bp, si
    sbb ah, [0xefc1]
    imul si, ax
    adc si, si
    mov esi, 0x379d62f9
    sbb esi, 0x15
    not esi
    neg si
    call save1
    align 16, nop
    times 13 nop
    call setup
    movsd
    nop
    rcr bp, cl
    cmpxchg bp, si
    nop
    sbb ah, [0xefc1]
    imul si, ax
    nop
    adc si, si
    mov esi, 0x379d62f9
    nop
    sbb esi, 0x15
    not esi
    nop
    neg si
    call save1
    align 16, nop
    times 13 nop
    call setup
    movsd
    rcr bp, cl
    nop
    cmpxchg bp, si
    sbb ah, [0xefc1]
    nop
    imul si, ax
    adc si, si
    nop
    mov esi, 0x379d62f9
    sbb esi, 0x15
    nop
    not esi
    neg si
    nop
    call save1
    dec byte [PASS]
    jnz C25
; case 26
    mov word [CUR], T + 1664
    mov byte [PASS], 2
C26:
    call setup
    nop
    jmp short $+2
    times 2 nop
    cmp al, bh
    nop
    jmp short $+2
    times 2 nop
    movzx dx, ah
    nop
    jmp short $+2
    times 2 nop
    add al, dh
    nop
    jmp short $+2
    times 2 nop
    sahf
    nop
    jmp short $+2
    times 2 nop
    movzx eax, word [0xed5c]
    nop
    jmp short $+2
    times 2 nop
    lahf
    nop
    jmp short $+2
    times 2 nop
    xchg eax, ecx
    nop
    jmp short $+2
    times 2 nop
    mov [bp+di], ax
    nop
    jmp short $+2
    times 2 nop
    rcl eax, 3
    nop
    jmp short $+2
    times 2 nop
    not eax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    cmp al, bh
    movzx dx, ah
    add al, dh
    sahf
    movzx eax, word [0xed5c]
    lahf
    xchg eax, ecx
    mov [bp+di], ax
    rcl eax, 3
    not eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    cmp al, bh
    nop
    movzx dx, ah
    add al, dh
    nop
    sahf
    movzx eax, word [0xed5c]
    nop
    lahf
    xchg eax, ecx
    nop
    mov [bp+di], ax
    rcl eax, 3
    nop
    not eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    cmp al, bh
    movzx dx, ah
    nop
    add al, dh
    sahf
    nop
    movzx eax, word [0xed5c]
    lahf
    nop
    xchg eax, ecx
    mov [bp+di], ax
    nop
    rcl eax, 3
    not eax
    nop
    call save1
    dec byte [PASS]
    jnz C26
; case 27
    mov word [CUR], T + 1728
    mov byte [PASS], 2
C27:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xadd ch, ch
    nop
    jmp short $+2
    times 2 nop
    not cl
    nop
    jmp short $+2
    times 2 nop
    xchg ecx, [0x15b0]
    nop
    jmp short $+2
    times 2 nop
    rcl edi, 3
    nop
    jmp short $+2
    times 2 nop
    sbb edi, edi
    nop
    jmp short $+2
    times 2 nop
    setz bh
    nop
    jmp short $+2
    times 2 nop
    cmpxchg bx, dx
    nop
    jmp short $+2
    times 2 nop
    sbb esi, [0x9268]
    nop
    jmp short $+2
    times 2 nop
    sar esi, cl
    nop
    jmp short $+2
    times 2 nop
    xadd ch, bl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xadd ch, ch
    not cl
    xchg ecx, [0x15b0]
    rcl edi, 3
    sbb edi, edi
    setz bh
    cmpxchg bx, dx
    sbb esi, [0x9268]
    sar esi, cl
    xadd ch, bl
    call save1
    align 16, nop
    times 13 nop
    call setup
    xadd ch, ch
    nop
    not cl
    xchg ecx, [0x15b0]
    nop
    rcl edi, 3
    sbb edi, edi
    nop
    setz bh
    cmpxchg bx, dx
    nop
    sbb esi, [0x9268]
    sar esi, cl
    nop
    xadd ch, bl
    call save1
    align 16, nop
    times 13 nop
    call setup
    xadd ch, ch
    not cl
    nop
    xchg ecx, [0x15b0]
    rcl edi, 3
    nop
    sbb edi, edi
    setz bh
    nop
    cmpxchg bx, dx
    sbb esi, [0x9268]
    nop
    sar esi, cl
    xadd ch, bl
    nop
    call save1
    dec byte [PASS]
    jnz C27
; case 28
    mov word [CUR], T + 1792
    mov byte [PASS], 2
C28:
    call setup
    nop
    jmp short $+2
    times 2 nop
    bswap ecx
    nop
    jmp short $+2
    times 2 nop
    rol ax, cl
    nop
    jmp short $+2
    times 2 nop
    mul ax
    nop
    jmp short $+2
    times 2 nop
    inc eax
    nop
    jmp short $+2
    times 2 nop
    mov [bx+si], eax
    nop
    jmp short $+2
    times 2 nop
    shl eax, 8
    nop
    jmp short $+2
    times 2 nop
    mov ax, 0x986e
    nop
    jmp short $+2
    times 2 nop
    neg al
    nop
    jmp short $+2
    times 2 nop
    jz short $+3
    inc di
    nop
    jmp short $+2
    times 2 nop
    mov al, 0x8c
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    bswap ecx
    rol ax, cl
    mul ax
    inc eax
    mov [bx+si], eax
    shl eax, 8
    mov ax, 0x986e
    neg al
    jz short $+3
    inc di
    mov al, 0x8c
    call save1
    align 16, nop
    times 13 nop
    call setup
    bswap ecx
    nop
    rol ax, cl
    mul ax
    nop
    inc eax
    mov [bx+si], eax
    nop
    shl eax, 8
    mov ax, 0x986e
    nop
    neg al
    jz short $+3
    inc di
    nop
    mov al, 0x8c
    call save1
    align 16, nop
    times 13 nop
    call setup
    bswap ecx
    rol ax, cl
    nop
    mul ax
    inc eax
    nop
    mov [bx+si], eax
    shl eax, 8
    nop
    mov ax, 0x986e
    neg al
    nop
    jz short $+3
    inc di
    mov al, 0x8c
    nop
    call save1
    dec byte [PASS]
    jnz C28
; case 29
    mov word [CUR], T + 1856
    mov byte [PASS], 2
C29:
    call setup
    nop
    jmp short $+2
    times 2 nop
    not ch
    nop
    jmp short $+2
    times 2 nop
    mov ch, 0x68
    nop
    jmp short $+2
    times 2 nop
    mov ebp, [0x2d2c]
    nop
    jmp short $+2
    times 2 nop
    bt ebp, ebp
    nop
    jmp short $+2
    times 2 nop
    aam
    nop
    jmp short $+2
    times 2 nop
    xadd ax, ax
    nop
    jmp short $+2
    times 2 nop
    push ax
    nop
    jmp short $+2
    times 2 nop
    xadd ah, cl
    nop
    jmp short $+2
    times 2 nop
    neg ah
    nop
    jmp short $+2
    times 2 nop
    mov ax, ax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    not ch
    mov ch, 0x68
    mov ebp, [0x2d2c]
    bt ebp, ebp
    aam
    xadd ax, ax
    push ax
    xadd ah, cl
    neg ah
    mov ax, ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    not ch
    nop
    mov ch, 0x68
    mov ebp, [0x2d2c]
    nop
    bt ebp, ebp
    aam
    nop
    xadd ax, ax
    push ax
    nop
    xadd ah, cl
    neg ah
    nop
    mov ax, ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    not ch
    mov ch, 0x68
    nop
    mov ebp, [0x2d2c]
    bt ebp, ebp
    nop
    aam
    xadd ax, ax
    nop
    push ax
    xadd ah, cl
    nop
    neg ah
    mov ax, ax
    nop
    call save1
    dec byte [PASS]
    jnz C29
; case 30
    mov word [CUR], T + 1920
    mov byte [PASS], 2
C30:
    call setup
    nop
    jmp short $+2
    times 2 nop
    sbb cl, bl
    nop
    jmp short $+2
    times 2 nop
    lahf
    nop
    jmp short $+2
    times 2 nop
    cmp eax, eax
    nop
    jmp short $+2
    times 2 nop
    sbb dx, dx
    nop
    jmp short $+2
    times 2 nop
    rcl dl, 3
    nop
    jmp short $+2
    times 2 nop
    rol dl, 9
    nop
    jmp short $+2
    times 2 nop
    mov edx, 0x3f7873a6
    nop
    jmp short $+2
    times 2 nop
    xadd bl, ch
    nop
    jmp short $+2
    times 2 nop
    shl ebx, cl
    nop
    jmp short $+2
    times 2 nop
    pop bx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    sbb cl, bl
    lahf
    cmp eax, eax
    sbb dx, dx
    rcl dl, 3
    rol dl, 9
    mov edx, 0x3f7873a6
    xadd bl, ch
    shl ebx, cl
    pop bx
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb cl, bl
    nop
    lahf
    cmp eax, eax
    nop
    sbb dx, dx
    rcl dl, 3
    nop
    rol dl, 9
    mov edx, 0x3f7873a6
    nop
    xadd bl, ch
    shl ebx, cl
    nop
    pop bx
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb cl, bl
    lahf
    nop
    cmp eax, eax
    sbb dx, dx
    nop
    rcl dl, 3
    rol dl, 9
    nop
    mov edx, 0x3f7873a6
    xadd bl, ch
    nop
    shl ebx, cl
    pop bx
    nop
    call save1
    dec byte [PASS]
    jnz C30
; case 31
    mov word [CUR], T + 1984
    mov byte [PASS], 2
C31:
    call setup
    nop
    jmp short $+2
    times 2 nop
    inc bp
    nop
    jmp short $+2
    times 2 nop
    setz bh
    nop
    jmp short $+2
    times 2 nop
    rcr bx, 1
    nop
    jmp short $+2
    times 2 nop
    sub dl, bh
    nop
    jmp short $+2
    times 2 nop
    imul edi, edx
    nop
    jmp short $+2
    times 2 nop
    aad 65
    nop
    jmp short $+2
    times 2 nop
    movsx eax, di
    nop
    jmp short $+2
    times 2 nop
    xadd ax, ax
    nop
    jmp short $+2
    times 2 nop
    adc al, al
    nop
    jmp short $+2
    times 2 nop
    btr ax, ax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    inc bp
    setz bh
    rcr bx, 1
    sub dl, bh
    imul edi, edx
    aad 65
    movsx eax, di
    xadd ax, ax
    adc al, al
    btr ax, ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    inc bp
    nop
    setz bh
    rcr bx, 1
    nop
    sub dl, bh
    imul edi, edx
    nop
    aad 65
    movsx eax, di
    nop
    xadd ax, ax
    adc al, al
    nop
    btr ax, ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    inc bp
    setz bh
    nop
    rcr bx, 1
    sub dl, bh
    nop
    imul edi, edx
    aad 65
    nop
    movsx eax, di
    xadd ax, ax
    nop
    adc al, al
    btr ax, ax
    nop
    call save1
    dec byte [PASS]
    jnz C31
; case 32
    mov word [CUR], T + 2048
    mov byte [PASS], 2
C32:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov bh, [0xeb11]
    nop
    jmp short $+2
    times 2 nop
    imul bx, bx
    nop
    jmp short $+2
    times 2 nop
    neg bl
    nop
    jmp short $+2
    times 2 nop
    sbb ebx, ebx
    nop
    jmp short $+2
    times 2 nop
    lodsb
    nop
    jmp short $+2
    times 2 nop
    sahf
    nop
    jmp short $+2
    times 2 nop
    adc al, dl
    nop
    jmp short $+2
    times 2 nop
    stosd
    nop
    jmp short $+2
    times 2 nop
    ror di, cl
    nop
    jmp short $+2
    times 2 nop
    adc di, di
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov bh, [0xeb11]
    imul bx, bx
    neg bl
    sbb ebx, ebx
    lodsb
    sahf
    adc al, dl
    stosd
    ror di, cl
    adc di, di
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov bh, [0xeb11]
    nop
    imul bx, bx
    neg bl
    nop
    sbb ebx, ebx
    lodsb
    nop
    sahf
    adc al, dl
    nop
    stosd
    ror di, cl
    nop
    adc di, di
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov bh, [0xeb11]
    imul bx, bx
    nop
    neg bl
    sbb ebx, ebx
    nop
    lodsb
    sahf
    nop
    adc al, dl
    stosd
    nop
    ror di, cl
    adc di, di
    nop
    call save1
    dec byte [PASS]
    jnz C32
; case 33
    mov word [CUR], T + 2112
    mov byte [PASS], 2
C33:
    call setup
    nop
    jmp short $+2
    times 2 nop
    dec ch
    nop
    jmp short $+2
    times 2 nop
    cmpxchg ch, ah
    nop
    jmp short $+2
    times 2 nop
    imul eax, edi
    nop
    jmp short $+2
    times 2 nop
    movsd
    nop
    jmp short $+2
    times 2 nop
    movsx eax, ah
    nop
    jmp short $+2
    times 2 nop
    xchg bx, bx
    nop
    jmp short $+2
    times 2 nop
    mov ebp, [bx+di]
    nop
    jmp short $+2
    times 2 nop
    aaa
    nop
    jmp short $+2
    times 2 nop
    xor ax, 0x7f
    nop
    jmp short $+2
    times 2 nop
    cmpxchg ah, ch
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    dec ch
    cmpxchg ch, ah
    imul eax, edi
    movsd
    movsx eax, ah
    xchg bx, bx
    mov ebp, [bx+di]
    aaa
    xor ax, 0x7f
    cmpxchg ah, ch
    call save1
    align 16, nop
    times 13 nop
    call setup
    dec ch
    nop
    cmpxchg ch, ah
    imul eax, edi
    nop
    movsd
    movsx eax, ah
    nop
    xchg bx, bx
    mov ebp, [bx+di]
    nop
    aaa
    xor ax, 0x7f
    nop
    cmpxchg ah, ch
    call save1
    align 16, nop
    times 13 nop
    call setup
    dec ch
    cmpxchg ch, ah
    nop
    imul eax, edi
    movsd
    nop
    movsx eax, ah
    xchg bx, bx
    nop
    mov ebp, [bx+di]
    aaa
    nop
    xor ax, 0x7f
    cmpxchg ah, ch
    nop
    call save1
    dec byte [PASS]
    jnz C33
; case 34
    mov word [CUR], T + 2176
    mov byte [PASS], 2
C34:
    call setup
    nop
    jmp short $+2
    times 2 nop
    movzx edi, ah
    nop
    jmp short $+2
    times 2 nop
    mov eax, [di]
    nop
    jmp short $+2
    times 2 nop
    sbb ax, ax
    nop
    jmp short $+2
    times 2 nop
    sahf
    nop
    jmp short $+2
    times 2 nop
    ror ah, cl
    nop
    jmp short $+2
    times 2 nop
    xadd al, al
    nop
    jmp short $+2
    times 2 nop
    not ah
    nop
    jmp short $+2
    times 2 nop
    inc ah
    nop
    jmp short $+2
    times 2 nop
    sbb dl, ah
    nop
    jmp short $+2
    times 2 nop
    adc edx, eax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    movzx edi, ah
    mov eax, [di]
    sbb ax, ax
    sahf
    ror ah, cl
    xadd al, al
    not ah
    inc ah
    sbb dl, ah
    adc edx, eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    movzx edi, ah
    nop
    mov eax, [di]
    sbb ax, ax
    nop
    sahf
    ror ah, cl
    nop
    xadd al, al
    not ah
    nop
    inc ah
    sbb dl, ah
    nop
    adc edx, eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    movzx edi, ah
    mov eax, [di]
    nop
    sbb ax, ax
    sahf
    nop
    ror ah, cl
    xadd al, al
    nop
    not ah
    inc ah
    nop
    sbb dl, ah
    adc edx, eax
    nop
    call save1
    dec byte [PASS]
    jnz C34
; case 35
    mov word [CUR], T + 2240
    mov byte [PASS], 2
C35:
    call setup
    nop
    jmp short $+2
    times 2 nop
    cmpxchg bp, di
    nop
    jmp short $+2
    times 2 nop
    rol word [bp+si], cl
    nop
    jmp short $+2
    times 2 nop
    mov di, 0x3a55
    nop
    jmp short $+2
    times 2 nop
    mov si, [bx+di]
    nop
    jmp short $+2
    times 2 nop
    xchg esi, [si]
    nop
    jmp short $+2
    times 2 nop
    mov dl, [0xeb6f]
    nop
    jmp short $+2
    times 2 nop
    setc dh
    nop
    jmp short $+2
    times 2 nop
    imul si, bp
    nop
    jmp short $+2
    times 2 nop
    mov bp, [0x452]
    nop
    jmp short $+2
    times 2 nop
    cmpxchg al, dh
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    cmpxchg bp, di
    rol word [bp+si], cl
    mov di, 0x3a55
    mov si, [bx+di]
    xchg esi, [si]
    mov dl, [0xeb6f]
    setc dh
    imul si, bp
    mov bp, [0x452]
    cmpxchg al, dh
    call save1
    align 16, nop
    times 13 nop
    call setup
    cmpxchg bp, di
    nop
    rol word [bp+si], cl
    mov di, 0x3a55
    nop
    mov si, [bx+di]
    xchg esi, [si]
    nop
    mov dl, [0xeb6f]
    setc dh
    nop
    imul si, bp
    mov bp, [0x452]
    nop
    cmpxchg al, dh
    call save1
    align 16, nop
    times 13 nop
    call setup
    cmpxchg bp, di
    rol word [bp+si], cl
    nop
    mov di, 0x3a55
    mov si, [bx+di]
    nop
    xchg esi, [si]
    mov dl, [0xeb6f]
    nop
    setc dh
    imul si, bp
    nop
    mov bp, [0x452]
    cmpxchg al, dh
    nop
    call save1
    dec byte [PASS]
    jnz C35
; case 36
    mov word [CUR], T + 2304
    mov byte [PASS], 2
C36:
    call setup
    nop
    jmp short $+2
    times 2 nop
    cmpxchg ax, bp
    nop
    jmp short $+2
    times 2 nop
    mov ax, [0xecc8]
    nop
    jmp short $+2
    times 2 nop
    sub edx, [0xe6ba]
    nop
    jmp short $+2
    times 2 nop
    mov [0x5f39], ch
    nop
    jmp short $+2
    times 2 nop
    btr ecx, ebx
    nop
    jmp short $+2
    times 2 nop
    lahf
    nop
    jmp short $+2
    times 2 nop
    neg al
    nop
    jmp short $+2
    times 2 nop
    adc ax, ax
    nop
    jmp short $+2
    times 2 nop
    mov ax, bx
    nop
    jmp short $+2
    times 2 nop
    sbb esi, eax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    cmpxchg ax, bp
    mov ax, [0xecc8]
    sub edx, [0xe6ba]
    mov [0x5f39], ch
    btr ecx, ebx
    lahf
    neg al
    adc ax, ax
    mov ax, bx
    sbb esi, eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    cmpxchg ax, bp
    nop
    mov ax, [0xecc8]
    sub edx, [0xe6ba]
    nop
    mov [0x5f39], ch
    btr ecx, ebx
    nop
    lahf
    neg al
    nop
    adc ax, ax
    mov ax, bx
    nop
    sbb esi, eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    cmpxchg ax, bp
    mov ax, [0xecc8]
    nop
    sub edx, [0xe6ba]
    mov [0x5f39], ch
    nop
    btr ecx, ebx
    lahf
    nop
    neg al
    adc ax, ax
    nop
    mov ax, bx
    sbb esi, eax
    nop
    call save1
    dec byte [PASS]
    jnz C36
; case 37
    mov word [CUR], T + 2368
    mov byte [PASS], 2
C37:
    call setup
    nop
    jmp short $+2
    times 2 nop
    adc esi, edi
    nop
    jmp short $+2
    times 2 nop
    aam
    nop
    jmp short $+2
    times 2 nop
    imul eax, eax
    nop
    jmp short $+2
    times 2 nop
    xadd ch, ah
    nop
    jmp short $+2
    times 2 nop
    mov ah, al
    nop
    jmp short $+2
    times 2 nop
    inc ah
    nop
    jmp short $+2
    times 2 nop
    cmpxchg eax, ecx
    nop
    jmp short $+2
    times 2 nop
    rcl eax, 1
    nop
    jmp short $+2
    times 2 nop
    shr ax, 1
    nop
    jmp short $+2
    times 2 nop
    bswap eax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    adc esi, edi
    aam
    imul eax, eax
    xadd ch, ah
    mov ah, al
    inc ah
    cmpxchg eax, ecx
    rcl eax, 1
    shr ax, 1
    bswap eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    adc esi, edi
    nop
    aam
    imul eax, eax
    nop
    xadd ch, ah
    mov ah, al
    nop
    inc ah
    cmpxchg eax, ecx
    nop
    rcl eax, 1
    shr ax, 1
    nop
    bswap eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    adc esi, edi
    aam
    nop
    imul eax, eax
    xadd ch, ah
    nop
    mov ah, al
    inc ah
    nop
    cmpxchg eax, ecx
    rcl eax, 1
    nop
    shr ax, 1
    bswap eax
    nop
    call save1
    dec byte [PASS]
    jnz C37
; case 38
    mov word [CUR], T + 2432
    mov byte [PASS], 2
C38:
    call setup
    nop
    jmp short $+2
    times 2 nop
    shl ax, 8
    nop
    jmp short $+2
    times 2 nop
    push bx
    nop
    jmp short $+2
    times 2 nop
    mov al, [bp+si]
    nop
    jmp short $+2
    times 2 nop
    lahf
    nop
    jmp short $+2
    times 2 nop
    inc eax
    nop
    jmp short $+2
    times 2 nop
    adc [bp+di], eax
    nop
    jmp short $+2
    times 2 nop
    ror eax, cl
    nop
    jmp short $+2
    times 2 nop
    mov [bx], ax
    nop
    jmp short $+2
    times 2 nop
    movsx esi, ah
    nop
    jmp short $+2
    times 2 nop
    setz ch
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    shl ax, 8
    push bx
    mov al, [bp+si]
    lahf
    inc eax
    adc [bp+di], eax
    ror eax, cl
    mov [bx], ax
    movsx esi, ah
    setz ch
    call save1
    align 16, nop
    times 13 nop
    call setup
    shl ax, 8
    nop
    push bx
    mov al, [bp+si]
    nop
    lahf
    inc eax
    nop
    adc [bp+di], eax
    ror eax, cl
    nop
    mov [bx], ax
    movsx esi, ah
    nop
    setz ch
    call save1
    align 16, nop
    times 13 nop
    call setup
    shl ax, 8
    push bx
    nop
    mov al, [bp+si]
    lahf
    nop
    inc eax
    adc [bp+di], eax
    nop
    ror eax, cl
    mov [bx], ax
    nop
    movsx esi, ah
    setz ch
    nop
    call save1
    dec byte [PASS]
    jnz C38
; case 39
    mov word [CUR], T + 2496
    mov byte [PASS], 2
C39:
    call setup
    nop
    jmp short $+2
    times 2 nop
    setnc al
    nop
    jmp short $+2
    times 2 nop
    sbb al, al
    nop
    jmp short $+2
    times 2 nop
    cmpxchg eax, ebp
    nop
    jmp short $+2
    times 2 nop
    stosb
    nop
    jmp short $+2
    times 2 nop
    sbb ebp, edi
    nop
    jmp short $+2
    times 2 nop
    imul bp, bp
    nop
    jmp short $+2
    times 2 nop
    not bp
    nop
    jmp short $+2
    times 2 nop
    inc cl
    nop
    jmp short $+2
    times 2 nop
    mul cx
    nop
    jmp short $+2
    times 2 nop
    sbb al, al
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    setnc al
    sbb al, al
    cmpxchg eax, ebp
    stosb
    sbb ebp, edi
    imul bp, bp
    not bp
    inc cl
    mul cx
    sbb al, al
    call save1
    align 16, nop
    times 13 nop
    call setup
    setnc al
    nop
    sbb al, al
    cmpxchg eax, ebp
    nop
    stosb
    sbb ebp, edi
    nop
    imul bp, bp
    not bp
    nop
    inc cl
    mul cx
    nop
    sbb al, al
    call save1
    align 16, nop
    times 13 nop
    call setup
    setnc al
    sbb al, al
    nop
    cmpxchg eax, ebp
    stosb
    nop
    sbb ebp, edi
    imul bp, bp
    nop
    not bp
    inc cl
    nop
    mul cx
    sbb al, al
    nop
    call save1
    dec byte [PASS]
    jnz C39
; case 40
    mov word [CUR], T + 2560
    mov byte [PASS], 2
C40:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xadd bl, bh
    nop
    jmp short $+2
    times 2 nop
    mov dword [bx], 0x8745a621
    nop
    jmp short $+2
    times 2 nop
    cmpxchg ebx, ecx
    nop
    jmp short $+2
    times 2 nop
    mov bh, 0xa3
    nop
    jmp short $+2
    times 2 nop
    mov di, [bx+si]
    nop
    jmp short $+2
    times 2 nop
    shrd di, cx, 13
    nop
    jmp short $+2
    times 2 nop
    bsf ecx, edi
    nop
    jmp short $+2
    times 2 nop
    bsf ecx, edi
    nop
    jmp short $+2
    times 2 nop
    lea di, [bx+si]
    nop
    jmp short $+2
    times 2 nop
    xchg di, di
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xadd bl, bh
    mov dword [bx], 0x8745a621
    cmpxchg ebx, ecx
    mov bh, 0xa3
    mov di, [bx+si]
    shrd di, cx, 13
    bsf ecx, edi
    bsf ecx, edi
    lea di, [bx+si]
    xchg di, di
    call save1
    align 16, nop
    times 13 nop
    call setup
    xadd bl, bh
    nop
    mov dword [bx], 0x8745a621
    cmpxchg ebx, ecx
    nop
    mov bh, 0xa3
    mov di, [bx+si]
    nop
    shrd di, cx, 13
    bsf ecx, edi
    nop
    bsf ecx, edi
    lea di, [bx+si]
    nop
    xchg di, di
    call save1
    align 16, nop
    times 13 nop
    call setup
    xadd bl, bh
    mov dword [bx], 0x8745a621
    nop
    cmpxchg ebx, ecx
    mov bh, 0xa3
    nop
    mov di, [bx+si]
    shrd di, cx, 13
    nop
    bsf ecx, edi
    bsf ecx, edi
    nop
    lea di, [bx+si]
    xchg di, di
    nop
    call save1
    dec byte [PASS]
    jnz C40
; case 41
    mov word [CUR], T + 2624
    mov byte [PASS], 2
C41:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov [0x9e20], esi
    nop
    jmp short $+2
    times 2 nop
    bswap edi
    nop
    jmp short $+2
    times 2 nop
    mov eax, [bp+di]
    nop
    jmp short $+2
    times 2 nop
    xchg edx, [0x3264]
    nop
    jmp short $+2
    times 2 nop
    stc
    nop
    jmp short $+2
    times 2 nop
    xadd dx, dx
    nop
    jmp short $+2
    times 2 nop
    cmpxchg bh, ch
    nop
    jmp short $+2
    times 2 nop
    rcl bl, 1
    nop
    jmp short $+2
    times 2 nop
    movzx ebp, bl
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov [0x9e20], esi
    bswap edi
    mov eax, [bp+di]
    xchg edx, [0x3264]
    stc
    xadd dx, dx
    cmpxchg bh, ch
    rcl bl, 1
    movzx ebp, bl
    lodsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [0x9e20], esi
    nop
    bswap edi
    mov eax, [bp+di]
    nop
    xchg edx, [0x3264]
    stc
    nop
    xadd dx, dx
    cmpxchg bh, ch
    nop
    rcl bl, 1
    movzx ebp, bl
    nop
    lodsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [0x9e20], esi
    bswap edi
    nop
    mov eax, [bp+di]
    xchg edx, [0x3264]
    nop
    stc
    xadd dx, dx
    nop
    cmpxchg bh, ch
    rcl bl, 1
    nop
    movzx ebp, bl
    lodsd
    nop
    call save1
    dec byte [PASS]
    jnz C41
; case 42
    mov word [CUR], T + 2688
    mov byte [PASS], 2
C42:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov [0xc167], bl
    nop
    jmp short $+2
    times 2 nop
    mov edx, [0xecec]
    nop
    jmp short $+2
    times 2 nop
    sbb dh, dh
    nop
    jmp short $+2
    times 2 nop
    movsb
    nop
    jmp short $+2
    times 2 nop
    xadd dh, ah
    nop
    jmp short $+2
    times 2 nop
    bswap eax
    nop
    jmp short $+2
    times 2 nop
    xchg al, bh
    nop
    jmp short $+2
    times 2 nop
    mov ah, 0x6a
    nop
    jmp short $+2
    times 2 nop
    aaa
    nop
    jmp short $+2
    times 2 nop
    sub al, [0xe76a]
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov [0xc167], bl
    mov edx, [0xecec]
    sbb dh, dh
    movsb
    xadd dh, ah
    bswap eax
    xchg al, bh
    mov ah, 0x6a
    aaa
    sub al, [0xe76a]
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [0xc167], bl
    nop
    mov edx, [0xecec]
    sbb dh, dh
    nop
    movsb
    xadd dh, ah
    nop
    bswap eax
    xchg al, bh
    nop
    mov ah, 0x6a
    aaa
    nop
    sub al, [0xe76a]
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [0xc167], bl
    mov edx, [0xecec]
    nop
    sbb dh, dh
    movsb
    nop
    xadd dh, ah
    bswap eax
    nop
    xchg al, bh
    mov ah, 0x6a
    nop
    aaa
    sub al, [0xe76a]
    nop
    call save1
    dec byte [PASS]
    jnz C42
; case 43
    mov word [CUR], T + 2752
    mov byte [PASS], 2
C43:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xor cx, 0x1
    nop
    jmp short $+2
    times 2 nop
    dec dl
    nop
    jmp short $+2
    times 2 nop
    neg eax
    nop
    jmp short $+2
    times 2 nop
    sar al, 3
    nop
    jmp short $+2
    times 2 nop
    add ax, 0x1
    nop
    jmp short $+2
    times 2 nop
    shl ax, cl
    nop
    jmp short $+2
    times 2 nop
    sbb [0x249b], al
    nop
    jmp short $+2
    times 2 nop
    mov al, 0x27
    nop
    jmp short $+2
    times 2 nop
    btc eax, ebp
    nop
    jmp short $+2
    times 2 nop
    xchg ax, [0x1053]
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xor cx, 0x1
    dec dl
    neg eax
    sar al, 3
    add ax, 0x1
    shl ax, cl
    sbb [0x249b], al
    mov al, 0x27
    btc eax, ebp
    xchg ax, [0x1053]
    call save1
    align 16, nop
    times 13 nop
    call setup
    xor cx, 0x1
    nop
    dec dl
    neg eax
    nop
    sar al, 3
    add ax, 0x1
    nop
    shl ax, cl
    sbb [0x249b], al
    nop
    mov al, 0x27
    btc eax, ebp
    nop
    xchg ax, [0x1053]
    call save1
    align 16, nop
    times 13 nop
    call setup
    xor cx, 0x1
    dec dl
    nop
    neg eax
    sar al, 3
    nop
    add ax, 0x1
    shl ax, cl
    nop
    sbb [0x249b], al
    mov al, 0x27
    nop
    btc eax, ebp
    xchg ax, [0x1053]
    nop
    call save1
    dec byte [PASS]
    jnz C43
; case 44
    mov word [CUR], T + 2816
    mov byte [PASS], 2
C44:
    call setup
    nop
    jmp short $+2
    times 2 nop
    btr di, cx
    nop
    jmp short $+2
    times 2 nop
    sar word [0xc772], cl
    nop
    jmp short $+2
    times 2 nop
    adc bl, bl
    nop
    jmp short $+2
    times 2 nop
    setc ch
    nop
    jmp short $+2
    times 2 nop
    mov [0x2e23], ecx
    nop
    jmp short $+2
    times 2 nop
    jo short $+3
    inc dx
    nop
    jmp short $+2
    times 2 nop
    mov dl, bl
    nop
    jmp short $+2
    times 2 nop
    cmpxchg edx, eax
    nop
    jmp short $+2
    times 2 nop
    mov bl, al
    nop
    jmp short $+2
    times 2 nop
    movzx ebx, ax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    btr di, cx
    sar word [0xc772], cl
    adc bl, bl
    setc ch
    mov [0x2e23], ecx
    jo short $+3
    inc dx
    mov dl, bl
    cmpxchg edx, eax
    mov bl, al
    movzx ebx, ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    btr di, cx
    nop
    sar word [0xc772], cl
    adc bl, bl
    nop
    setc ch
    mov [0x2e23], ecx
    nop
    jo short $+3
    inc dx
    mov dl, bl
    nop
    cmpxchg edx, eax
    mov bl, al
    nop
    movzx ebx, ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    btr di, cx
    sar word [0xc772], cl
    nop
    adc bl, bl
    setc ch
    nop
    mov [0x2e23], ecx
    jo short $+3
    inc dx
    nop
    mov dl, bl
    cmpxchg edx, eax
    nop
    mov bl, al
    movzx ebx, ax
    nop
    call save1
    dec byte [PASS]
    jnz C44
; case 45
    mov word [CUR], T + 2880
    mov byte [PASS], 2
C45:
    call setup
    nop
    jmp short $+2
    times 2 nop
    shrd ecx, eax, 26
    nop
    jmp short $+2
    times 2 nop
    mov [bx], ecx
    nop
    jmp short $+2
    times 2 nop
    das
    nop
    jmp short $+2
    times 2 nop
    btr ax, si
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    stc
    nop
    jmp short $+2
    times 2 nop
    salc
    nop
    jmp short $+2
    times 2 nop
    setbe ah
    nop
    jmp short $+2
    times 2 nop
    aad
    nop
    jmp short $+2
    times 2 nop
    mov ax, 0x75ae
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    shrd ecx, eax, 26
    mov [bx], ecx
    das
    btr ax, si
    lodsd
    stc
    salc
    setbe ah
    aad
    mov ax, 0x75ae
    call save1
    align 16, nop
    times 13 nop
    call setup
    shrd ecx, eax, 26
    nop
    mov [bx], ecx
    das
    nop
    btr ax, si
    lodsd
    nop
    stc
    salc
    nop
    setbe ah
    aad
    nop
    mov ax, 0x75ae
    call save1
    align 16, nop
    times 13 nop
    call setup
    shrd ecx, eax, 26
    mov [bx], ecx
    nop
    das
    btr ax, si
    nop
    lodsd
    stc
    nop
    salc
    setbe ah
    nop
    aad
    mov ax, 0x75ae
    nop
    call save1
    dec byte [PASS]
    jnz C45
; case 46
    mov word [CUR], T + 2944
    mov byte [PASS], 2
C46:
    call setup
    nop
    jmp short $+2
    times 2 nop
    rol dh, cl
    nop
    jmp short $+2
    times 2 nop
    xadd dh, ch
    nop
    jmp short $+2
    times 2 nop
    rcl dx, 1
    nop
    jmp short $+2
    times 2 nop
    sbb edx, [bp+16]
    nop
    jmp short $+2
    times 2 nop
    shrd si, dx, 4
    nop
    jmp short $+2
    times 2 nop
    sbb si, si
    nop
    jmp short $+2
    times 2 nop
    shl si, cl
    nop
    jmp short $+2
    times 2 nop
    bts esi, esi
    nop
    jmp short $+2
    times 2 nop
    xchg si, dx
    nop
    jmp short $+2
    times 2 nop
    cmpxchg al, dl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    rol dh, cl
    xadd dh, ch
    rcl dx, 1
    sbb edx, [bp+16]
    shrd si, dx, 4
    sbb si, si
    shl si, cl
    bts esi, esi
    xchg si, dx
    cmpxchg al, dl
    call save1
    align 16, nop
    times 13 nop
    call setup
    rol dh, cl
    nop
    xadd dh, ch
    rcl dx, 1
    nop
    sbb edx, [bp+16]
    shrd si, dx, 4
    nop
    sbb si, si
    shl si, cl
    nop
    bts esi, esi
    xchg si, dx
    nop
    cmpxchg al, dl
    call save1
    align 16, nop
    times 13 nop
    call setup
    rol dh, cl
    xadd dh, ch
    nop
    rcl dx, 1
    sbb edx, [bp+16]
    nop
    shrd si, dx, 4
    sbb si, si
    nop
    shl si, cl
    bts esi, esi
    nop
    xchg si, dx
    cmpxchg al, dl
    nop
    call save1
    dec byte [PASS]
    jnz C46
; case 47
    mov word [CUR], T + 3008
    mov byte [PASS], 2
C47:
    call setup
    nop
    jmp short $+2
    times 2 nop
    rol ax, cl
    nop
    jmp short $+2
    times 2 nop
    movsx esi, ch
    nop
    jmp short $+2
    times 2 nop
    inc si
    nop
    jmp short $+2
    times 2 nop
    or cx, 0x11
    nop
    jmp short $+2
    times 2 nop
    movzx eax, dl
    nop
    jmp short $+2
    times 2 nop
    cmpxchg al, bl
    nop
    jmp short $+2
    times 2 nop
    sbb bh, bh
    nop
    jmp short $+2
    times 2 nop
    sar bx, 3
    nop
    jmp short $+2
    times 2 nop
    add bh, bl
    nop
    jmp short $+2
    times 2 nop
    shr bl, cl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    rol ax, cl
    movsx esi, ch
    inc si
    or cx, 0x11
    movzx eax, dl
    cmpxchg al, bl
    sbb bh, bh
    sar bx, 3
    add bh, bl
    shr bl, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    rol ax, cl
    nop
    movsx esi, ch
    inc si
    nop
    or cx, 0x11
    movzx eax, dl
    nop
    cmpxchg al, bl
    sbb bh, bh
    nop
    sar bx, 3
    add bh, bl
    nop
    shr bl, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    rol ax, cl
    movsx esi, ch
    nop
    inc si
    or cx, 0x11
    nop
    movzx eax, dl
    cmpxchg al, bl
    nop
    sbb bh, bh
    sar bx, 3
    nop
    add bh, bl
    shr bl, cl
    nop
    call save1
    dec byte [PASS]
    jnz C47
; case 48
    mov word [CUR], T + 3072
    mov byte [PASS], 2
C48:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xchg ebp, [0x7ffc]
    nop
    jmp short $+2
    times 2 nop
    adc [bp+si], al
    nop
    jmp short $+2
    times 2 nop
    sbb bp, 0x55
    nop
    jmp short $+2
    times 2 nop
    mov ebx, 0x844b51e7
    nop
    jmp short $+2
    times 2 nop
    mov al, [bx+si]
    nop
    jmp short $+2
    times 2 nop
    sbb ax, 0x1
    nop
    jmp short $+2
    times 2 nop
    mov ax, [bp+di+0x5763]
    nop
    jmp short $+2
    times 2 nop
    mov bl, [0xc484]
    nop
    jmp short $+2
    times 2 nop
    mov bl, 0x21
    nop
    jmp short $+2
    times 2 nop
    sbb bx, [bx+di-112]
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xchg ebp, [0x7ffc]
    adc [bp+si], al
    sbb bp, 0x55
    mov ebx, 0x844b51e7
    mov al, [bx+si]
    sbb ax, 0x1
    mov ax, [bp+di+0x5763]
    mov bl, [0xc484]
    mov bl, 0x21
    sbb bx, [bx+di-112]
    call save1
    align 16, nop
    times 13 nop
    call setup
    xchg ebp, [0x7ffc]
    nop
    adc [bp+si], al
    sbb bp, 0x55
    nop
    mov ebx, 0x844b51e7
    mov al, [bx+si]
    nop
    sbb ax, 0x1
    mov ax, [bp+di+0x5763]
    nop
    mov bl, [0xc484]
    mov bl, 0x21
    nop
    sbb bx, [bx+di-112]
    call save1
    align 16, nop
    times 13 nop
    call setup
    xchg ebp, [0x7ffc]
    adc [bp+si], al
    nop
    sbb bp, 0x55
    mov ebx, 0x844b51e7
    nop
    mov al, [bx+si]
    sbb ax, 0x1
    nop
    mov ax, [bp+di+0x5763]
    mov bl, [0xc484]
    nop
    mov bl, 0x21
    sbb bx, [bx+di-112]
    nop
    call save1
    dec byte [PASS]
    jnz C48
; case 49
    mov word [CUR], T + 3136
    mov byte [PASS], 2
C49:
    call setup
    nop
    jmp short $+2
    times 2 nop
    cmpxchg cl, bh
    nop
    jmp short $+2
    times 2 nop
    neg al
    nop
    jmp short $+2
    times 2 nop
    sub ax, ax
    nop
    jmp short $+2
    times 2 nop
    adc dx, ax
    nop
    jmp short $+2
    times 2 nop
    mov ecx, edx
    nop
    jmp short $+2
    times 2 nop
    salc
    nop
    jmp short $+2
    times 2 nop
    adc eax, eax
    nop
    jmp short $+2
    times 2 nop
    shr ah, 8
    nop
    jmp short $+2
    times 2 nop
    mov ah, 0x8c
    nop
    jmp short $+2
    times 2 nop
    or ah, ah
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    cmpxchg cl, bh
    neg al
    sub ax, ax
    adc dx, ax
    mov ecx, edx
    salc
    adc eax, eax
    shr ah, 8
    mov ah, 0x8c
    or ah, ah
    call save1
    align 16, nop
    times 13 nop
    call setup
    cmpxchg cl, bh
    nop
    neg al
    sub ax, ax
    nop
    adc dx, ax
    mov ecx, edx
    nop
    salc
    adc eax, eax
    nop
    shr ah, 8
    mov ah, 0x8c
    nop
    or ah, ah
    call save1
    align 16, nop
    times 13 nop
    call setup
    cmpxchg cl, bh
    neg al
    nop
    sub ax, ax
    adc dx, ax
    nop
    mov ecx, edx
    salc
    nop
    adc eax, eax
    shr ah, 8
    nop
    mov ah, 0x8c
    or ah, ah
    nop
    call save1
    dec byte [PASS]
    jnz C49
; case 50
    mov word [CUR], T + 3200
    mov byte [PASS], 2
C50:
    call setup
    nop
    jmp short $+2
    times 2 nop
    not bp
    nop
    jmp short $+2
    times 2 nop
    mov bl, ch
    nop
    jmp short $+2
    times 2 nop
    shld dx, bp, 12
    nop
    jmp short $+2
    times 2 nop
    shld bx, dx, 5
    nop
    jmp short $+2
    times 2 nop
    rcr bl, 3
    nop
    jmp short $+2
    times 2 nop
    mov eax, 0x9fd754af
    nop
    jmp short $+2
    times 2 nop
    lahf
    nop
    jmp short $+2
    times 2 nop
    mov [0x3a17], ah
    nop
    jmp short $+2
    times 2 nop
    mov ecx, eax
    nop
    jmp short $+2
    times 2 nop
    setc bh
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    not bp
    mov bl, ch
    shld dx, bp, 12
    shld bx, dx, 5
    rcr bl, 3
    mov eax, 0x9fd754af
    lahf
    mov [0x3a17], ah
    mov ecx, eax
    setc bh
    call save1
    align 16, nop
    times 13 nop
    call setup
    not bp
    nop
    mov bl, ch
    shld dx, bp, 12
    nop
    shld bx, dx, 5
    rcr bl, 3
    nop
    mov eax, 0x9fd754af
    lahf
    nop
    mov [0x3a17], ah
    mov ecx, eax
    nop
    setc bh
    call save1
    align 16, nop
    times 13 nop
    call setup
    not bp
    mov bl, ch
    nop
    shld dx, bp, 12
    shld bx, dx, 5
    nop
    rcr bl, 3
    mov eax, 0x9fd754af
    nop
    lahf
    mov [0x3a17], ah
    nop
    mov ecx, eax
    setc bh
    nop
    call save1
    dec byte [PASS]
    jnz C50
; case 51
    mov word [CUR], T + 3264
    mov byte [PASS], 2
C51:
    call setup
    nop
    jmp short $+2
    times 2 nop
    and [0xcb58], ecx
    nop
    jmp short $+2
    times 2 nop
    xchg ax, [bp+di+0x4bf8]
    nop
    jmp short $+2
    times 2 nop
    push ax
    nop
    jmp short $+2
    times 2 nop
    sbb bp, bp
    nop
    jmp short $+2
    times 2 nop
    movsx ebp, byte [0xa276]
    nop
    jmp short $+2
    times 2 nop
    adc dl, 0x1
    nop
    jmp short $+2
    times 2 nop
    xchg dl, dh
    nop
    jmp short $+2
    times 2 nop
    sbb cx, dx
    nop
    jmp short $+2
    times 2 nop
    salc
    nop
    jmp short $+2
    times 2 nop
    adc bp, 0xcac0
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    and [0xcb58], ecx
    xchg ax, [bp+di+0x4bf8]
    push ax
    sbb bp, bp
    movsx ebp, byte [0xa276]
    adc dl, 0x1
    xchg dl, dh
    sbb cx, dx
    salc
    adc bp, 0xcac0
    call save1
    align 16, nop
    times 13 nop
    call setup
    and [0xcb58], ecx
    nop
    xchg ax, [bp+di+0x4bf8]
    push ax
    nop
    sbb bp, bp
    movsx ebp, byte [0xa276]
    nop
    adc dl, 0x1
    xchg dl, dh
    nop
    sbb cx, dx
    salc
    nop
    adc bp, 0xcac0
    call save1
    align 16, nop
    times 13 nop
    call setup
    and [0xcb58], ecx
    xchg ax, [bp+di+0x4bf8]
    nop
    push ax
    sbb bp, bp
    nop
    movsx ebp, byte [0xa276]
    adc dl, 0x1
    nop
    xchg dl, dh
    sbb cx, dx
    nop
    salc
    adc bp, 0xcac0
    nop
    call save1
    dec byte [PASS]
    jnz C51
; case 52
    mov word [CUR], T + 3328
    mov byte [PASS], 2
C52:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov al, 0x2a
    nop
    jmp short $+2
    times 2 nop
    shr bx, 3
    nop
    jmp short $+2
    times 2 nop
    neg bl
    nop
    jmp short $+2
    times 2 nop
    setl bl
    nop
    jmp short $+2
    times 2 nop
    imul ebx
    nop
    jmp short $+2
    times 2 nop
    cwde
    nop
    jmp short $+2
    times 2 nop
    sbb ch, cl
    nop
    jmp short $+2
    times 2 nop
    movsd
    nop
    jmp short $+2
    times 2 nop
    mov dl, bh
    nop
    jmp short $+2
    times 2 nop
    mov dl, [bp+si]
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov al, 0x2a
    shr bx, 3
    neg bl
    setl bl
    imul ebx
    cwde
    sbb ch, cl
    movsd
    mov dl, bh
    mov dl, [bp+si]
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov al, 0x2a
    nop
    shr bx, 3
    neg bl
    nop
    setl bl
    imul ebx
    nop
    cwde
    sbb ch, cl
    nop
    movsd
    mov dl, bh
    nop
    mov dl, [bp+si]
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov al, 0x2a
    shr bx, 3
    nop
    neg bl
    setl bl
    nop
    imul ebx
    cwde
    nop
    sbb ch, cl
    movsd
    nop
    mov dl, bh
    mov dl, [bp+si]
    nop
    call save1
    dec byte [PASS]
    jnz C52
; case 53
    mov word [CUR], T + 3392
    mov byte [PASS], 2
C53:
    call setup
    nop
    jmp short $+2
    times 2 nop
    jp short $+3
    inc cx
    nop
    jmp short $+2
    times 2 nop
    sar cx, 2
    nop
    jmp short $+2
    times 2 nop
    mov edi, ecx
    nop
    jmp short $+2
    times 2 nop
    and di, 0xe304
    nop
    jmp short $+2
    times 2 nop
    mov [0xc93a], bl
    nop
    jmp short $+2
    times 2 nop
    mov [bx], edi
    nop
    jmp short $+2
    times 2 nop
    xadd di, di
    nop
    jmp short $+2
    times 2 nop
    mov ch, ah
    nop
    jmp short $+2
    times 2 nop
    shrd edi, ecx, cl
    nop
    jmp short $+2
    times 2 nop
    shr edi, 8
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    jp short $+3
    inc cx
    sar cx, 2
    mov edi, ecx
    and di, 0xe304
    mov [0xc93a], bl
    mov [bx], edi
    xadd di, di
    mov ch, ah
    shrd edi, ecx, cl
    shr edi, 8
    call save1
    align 16, nop
    times 13 nop
    call setup
    jp short $+3
    inc cx
    nop
    sar cx, 2
    mov edi, ecx
    nop
    and di, 0xe304
    mov [0xc93a], bl
    nop
    mov [bx], edi
    xadd di, di
    nop
    mov ch, ah
    shrd edi, ecx, cl
    nop
    shr edi, 8
    call save1
    align 16, nop
    times 13 nop
    call setup
    jp short $+3
    inc cx
    sar cx, 2
    nop
    mov edi, ecx
    and di, 0xe304
    nop
    mov [0xc93a], bl
    mov [bx], edi
    nop
    xadd di, di
    mov ch, ah
    nop
    shrd edi, ecx, cl
    shr edi, 8
    nop
    call save1
    dec byte [PASS]
    jnz C53
; case 54
    mov word [CUR], T + 3456
    mov byte [PASS], 2
C54:
    call setup
    nop
    jmp short $+2
    times 2 nop
    cmpxchg al, dh
    nop
    jmp short $+2
    times 2 nop
    xadd ax, ax
    nop
    jmp short $+2
    times 2 nop
    stosb
    nop
    jmp short $+2
    times 2 nop
    dec eax
    nop
    jmp short $+2
    times 2 nop
    mov dl, ah
    nop
    jmp short $+2
    times 2 nop
    xchg edx, edi
    nop
    jmp short $+2
    times 2 nop
    stosd
    nop
    jmp short $+2
    times 2 nop
    neg bl
    nop
    jmp short $+2
    times 2 nop
    imul ebx, eax
    nop
    jmp short $+2
    times 2 nop
    setc bl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    cmpxchg al, dh
    xadd ax, ax
    stosb
    dec eax
    mov dl, ah
    xchg edx, edi
    stosd
    neg bl
    imul ebx, eax
    setc bl
    call save1
    align 16, nop
    times 13 nop
    call setup
    cmpxchg al, dh
    nop
    xadd ax, ax
    stosb
    nop
    dec eax
    mov dl, ah
    nop
    xchg edx, edi
    stosd
    nop
    neg bl
    imul ebx, eax
    nop
    setc bl
    call save1
    align 16, nop
    times 13 nop
    call setup
    cmpxchg al, dh
    xadd ax, ax
    nop
    stosb
    dec eax
    nop
    mov dl, ah
    xchg edx, edi
    nop
    stosd
    neg bl
    nop
    imul ebx, eax
    setc bl
    nop
    call save1
    dec byte [PASS]
    jnz C54
; case 55
    mov word [CUR], T + 3520
    mov byte [PASS], 2
C55:
    call setup
    nop
    jmp short $+2
    times 2 nop
    bswap ebp
    nop
    jmp short $+2
    times 2 nop
    inc esi
    nop
    jmp short $+2
    times 2 nop
    sbb si, si
    nop
    jmp short $+2
    times 2 nop
    sbb eax, eax
    nop
    jmp short $+2
    times 2 nop
    rcl esi, cl
    nop
    jmp short $+2
    times 2 nop
    neg si
    nop
    jmp short $+2
    times 2 nop
    mov [0x5391], esi
    nop
    jmp short $+2
    times 2 nop
    not si
    nop
    jmp short $+2
    times 2 nop
    movzx ebx, ch
    nop
    jmp short $+2
    times 2 nop
    rcl bp, 1
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    bswap ebp
    inc esi
    sbb si, si
    sbb eax, eax
    rcl esi, cl
    neg si
    mov [0x5391], esi
    not si
    movzx ebx, ch
    rcl bp, 1
    call save1
    align 16, nop
    times 13 nop
    call setup
    bswap ebp
    nop
    inc esi
    sbb si, si
    nop
    sbb eax, eax
    rcl esi, cl
    nop
    neg si
    mov [0x5391], esi
    nop
    not si
    movzx ebx, ch
    nop
    rcl bp, 1
    call save1
    align 16, nop
    times 13 nop
    call setup
    bswap ebp
    inc esi
    nop
    sbb si, si
    sbb eax, eax
    nop
    rcl esi, cl
    neg si
    nop
    mov [0x5391], esi
    not si
    nop
    movzx ebx, ch
    rcl bp, 1
    nop
    call save1
    dec byte [PASS]
    jnz C55
; case 56
    mov word [CUR], T + 3584
    mov byte [PASS], 2
C56:
    call setup
    nop
    jmp short $+2
    times 2 nop
    bswap edi
    nop
    jmp short $+2
    times 2 nop
    adc al, al
    nop
    jmp short $+2
    times 2 nop
    mul al
    nop
    jmp short $+2
    times 2 nop
    cmpxchg al, al
    nop
    jmp short $+2
    times 2 nop
    mov ax, 0x7ba8
    nop
    jmp short $+2
    times 2 nop
    mov eax, 0x64047899
    nop
    jmp short $+2
    times 2 nop
    mov dh, al
    nop
    jmp short $+2
    times 2 nop
    lodsb
    nop
    jmp short $+2
    times 2 nop
    bswap edi
    nop
    jmp short $+2
    times 2 nop
    rcl edi, 1
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    bswap edi
    adc al, al
    mul al
    cmpxchg al, al
    mov ax, 0x7ba8
    mov eax, 0x64047899
    mov dh, al
    lodsb
    bswap edi
    rcl edi, 1
    call save1
    align 16, nop
    times 13 nop
    call setup
    bswap edi
    nop
    adc al, al
    mul al
    nop
    cmpxchg al, al
    mov ax, 0x7ba8
    nop
    mov eax, 0x64047899
    mov dh, al
    nop
    lodsb
    bswap edi
    nop
    rcl edi, 1
    call save1
    align 16, nop
    times 13 nop
    call setup
    bswap edi
    adc al, al
    nop
    mul al
    cmpxchg al, al
    nop
    mov ax, 0x7ba8
    mov eax, 0x64047899
    nop
    mov dh, al
    lodsb
    nop
    bswap edi
    rcl edi, 1
    nop
    call save1
    dec byte [PASS]
    jnz C56
; case 57
    mov word [CUR], T + 3648
    mov byte [PASS], 2
C57:
    call setup
    nop
    jmp short $+2
    times 2 nop
    rcl al, 3
    nop
    jmp short $+2
    times 2 nop
    sar edi, 1
    nop
    jmp short $+2
    times 2 nop
    rol di, 3
    nop
    jmp short $+2
    times 2 nop
    cmpxchg bp, di
    nop
    jmp short $+2
    times 2 nop
    btr ax, bp
    nop
    jmp short $+2
    times 2 nop
    sbb ebp, ebp
    nop
    jmp short $+2
    times 2 nop
    dec dl
    nop
    jmp short $+2
    times 2 nop
    inc bp
    nop
    jmp short $+2
    times 2 nop
    movzx edx, dh
    nop
    jmp short $+2
    times 2 nop
    and bp, bp
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    rcl al, 3
    sar edi, 1
    rol di, 3
    cmpxchg bp, di
    btr ax, bp
    sbb ebp, ebp
    dec dl
    inc bp
    movzx edx, dh
    and bp, bp
    call save1
    align 16, nop
    times 13 nop
    call setup
    rcl al, 3
    nop
    sar edi, 1
    rol di, 3
    nop
    cmpxchg bp, di
    btr ax, bp
    nop
    sbb ebp, ebp
    dec dl
    nop
    inc bp
    movzx edx, dh
    nop
    and bp, bp
    call save1
    align 16, nop
    times 13 nop
    call setup
    rcl al, 3
    sar edi, 1
    nop
    rol di, 3
    cmpxchg bp, di
    nop
    btr ax, bp
    sbb ebp, ebp
    nop
    dec dl
    inc bp
    nop
    movzx edx, dh
    and bp, bp
    nop
    call save1
    dec byte [PASS]
    jnz C57
; case 58
    mov word [CUR], T + 3712
    mov byte [PASS], 2
C58:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xchg dl, bl
    nop
    jmp short $+2
    times 2 nop
    cmpxchg dx, ax
    nop
    jmp short $+2
    times 2 nop
    setbe dl
    nop
    jmp short $+2
    times 2 nop
    dec dx
    nop
    jmp short $+2
    times 2 nop
    mov dx, 0xc27b
    nop
    jmp short $+2
    times 2 nop
    xlatb
    nop
    jmp short $+2
    times 2 nop
    daa
    nop
    jmp short $+2
    times 2 nop
    aaa
    nop
    jmp short $+2
    times 2 nop
    cbw
    nop
    jmp short $+2
    times 2 nop
    bts eax, edi
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xchg dl, bl
    cmpxchg dx, ax
    setbe dl
    dec dx
    mov dx, 0xc27b
    xlatb
    daa
    aaa
    cbw
    bts eax, edi
    call save1
    align 16, nop
    times 13 nop
    call setup
    xchg dl, bl
    nop
    cmpxchg dx, ax
    setbe dl
    nop
    dec dx
    mov dx, 0xc27b
    nop
    xlatb
    daa
    nop
    aaa
    cbw
    nop
    bts eax, edi
    call save1
    align 16, nop
    times 13 nop
    call setup
    xchg dl, bl
    cmpxchg dx, ax
    nop
    setbe dl
    dec dx
    nop
    mov dx, 0xc27b
    xlatb
    nop
    daa
    aaa
    nop
    cbw
    bts eax, edi
    nop
    call save1
    dec byte [PASS]
    jnz C58
; case 59
    mov word [CUR], T + 3776
    mov byte [PASS], 2
C59:
    call setup
    nop
    jmp short $+2
    times 2 nop
    aad 33
    nop
    jmp short $+2
    times 2 nop
    mov al, 0x6
    nop
    jmp short $+2
    times 2 nop
    xor [0x7eb0], eax
    nop
    jmp short $+2
    times 2 nop
    mov ah, bh
    nop
    jmp short $+2
    times 2 nop
    stc
    nop
    jmp short $+2
    times 2 nop
    setz bl
    nop
    jmp short $+2
    times 2 nop
    lodsb
    nop
    jmp short $+2
    times 2 nop
    cmpxchg ax, bx
    nop
    jmp short $+2
    times 2 nop
    cmp al, 0x7f
    nop
    jmp short $+2
    times 2 nop
    cmpxchg eax, esi
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    aad 33
    mov al, 0x6
    xor [0x7eb0], eax
    mov ah, bh
    stc
    setz bl
    lodsb
    cmpxchg ax, bx
    cmp al, 0x7f
    cmpxchg eax, esi
    call save1
    align 16, nop
    times 13 nop
    call setup
    aad 33
    nop
    mov al, 0x6
    xor [0x7eb0], eax
    nop
    mov ah, bh
    stc
    nop
    setz bl
    lodsb
    nop
    cmpxchg ax, bx
    cmp al, 0x7f
    nop
    cmpxchg eax, esi
    call save1
    align 16, nop
    times 13 nop
    call setup
    aad 33
    mov al, 0x6
    nop
    xor [0x7eb0], eax
    mov ah, bh
    nop
    stc
    setz bl
    nop
    lodsb
    cmpxchg ax, bx
    nop
    cmp al, 0x7f
    cmpxchg eax, esi
    nop
    call save1
    dec byte [PASS]
    jnz C59
; case 60
    mov word [CUR], T + 3840
    mov byte [PASS], 2
C60:
    call setup
    nop
    jmp short $+2
    times 2 nop
    imul edx
    nop
    jmp short $+2
    times 2 nop
    xadd bl, ah
    nop
    jmp short $+2
    times 2 nop
    xadd al, ah
    nop
    jmp short $+2
    times 2 nop
    cmpxchg bp, ax
    nop
    jmp short $+2
    times 2 nop
    imul ax
    nop
    jmp short $+2
    times 2 nop
    pop ax
    nop
    jmp short $+2
    times 2 nop
    cmp ah, [0x7fd7]
    nop
    jmp short $+2
    times 2 nop
    mov dl, ah
    nop
    jmp short $+2
    times 2 nop
    bsf esi, edx
    nop
    jmp short $+2
    times 2 nop
    sbb si, si
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    imul edx
    xadd bl, ah
    xadd al, ah
    cmpxchg bp, ax
    imul ax
    pop ax
    cmp ah, [0x7fd7]
    mov dl, ah
    bsf esi, edx
    sbb si, si
    call save1
    align 16, nop
    times 13 nop
    call setup
    imul edx
    nop
    xadd bl, ah
    xadd al, ah
    nop
    cmpxchg bp, ax
    imul ax
    nop
    pop ax
    cmp ah, [0x7fd7]
    nop
    mov dl, ah
    bsf esi, edx
    nop
    sbb si, si
    call save1
    align 16, nop
    times 13 nop
    call setup
    imul edx
    xadd bl, ah
    nop
    xadd al, ah
    cmpxchg bp, ax
    nop
    imul ax
    pop ax
    nop
    cmp ah, [0x7fd7]
    mov dl, ah
    nop
    bsf esi, edx
    sbb si, si
    nop
    call save1
    dec byte [PASS]
    jnz C60
; case 61
    mov word [CUR], T + 3904
    mov byte [PASS], 2
C61:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xchg bl, [0x66f5]
    nop
    jmp short $+2
    times 2 nop
    stosb
    nop
    jmp short $+2
    times 2 nop
    rol bh, 5
    nop
    jmp short $+2
    times 2 nop
    sbb cl, cl
    nop
    jmp short $+2
    times 2 nop
    imul si, cx
    nop
    jmp short $+2
    times 2 nop
    shld si, bp, 12
    nop
    jmp short $+2
    times 2 nop
    neg bl
    nop
    jmp short $+2
    times 2 nop
    shr bh, cl
    nop
    jmp short $+2
    times 2 nop
    setc bh
    nop
    jmp short $+2
    times 2 nop
    mov bl, [bp+di+0x6113]
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xchg bl, [0x66f5]
    stosb
    rol bh, 5
    sbb cl, cl
    imul si, cx
    shld si, bp, 12
    neg bl
    shr bh, cl
    setc bh
    mov bl, [bp+di+0x6113]
    call save1
    align 16, nop
    times 13 nop
    call setup
    xchg bl, [0x66f5]
    nop
    stosb
    rol bh, 5
    nop
    sbb cl, cl
    imul si, cx
    nop
    shld si, bp, 12
    neg bl
    nop
    shr bh, cl
    setc bh
    nop
    mov bl, [bp+di+0x6113]
    call save1
    align 16, nop
    times 13 nop
    call setup
    xchg bl, [0x66f5]
    stosb
    nop
    rol bh, 5
    sbb cl, cl
    nop
    imul si, cx
    shld si, bp, 12
    nop
    neg bl
    shr bh, cl
    nop
    setc bh
    mov bl, [bp+di+0x6113]
    nop
    call save1
    dec byte [PASS]
    jnz C61
; case 62
    mov word [CUR], T + 3968
    mov byte [PASS], 2
C62:
    call setup
    nop
    jmp short $+2
    times 2 nop
    pop di
    nop
    jmp short $+2
    times 2 nop
    mov [di], bp
    nop
    jmp short $+2
    times 2 nop
    and al, dh
    nop
    jmp short $+2
    times 2 nop
    salc
    nop
    jmp short $+2
    times 2 nop
    or al, [0xead6]
    nop
    jmp short $+2
    times 2 nop
    shr ebx, 3
    nop
    jmp short $+2
    times 2 nop
    rcr ebx, 1
    nop
    jmp short $+2
    times 2 nop
    adc ebx, 0x3f
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    adc ax, ax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    pop di
    mov [di], bp
    and al, dh
    salc
    or al, [0xead6]
    shr ebx, 3
    rcr ebx, 1
    adc ebx, 0x3f
    lodsd
    adc ax, ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    pop di
    nop
    mov [di], bp
    and al, dh
    nop
    salc
    or al, [0xead6]
    nop
    shr ebx, 3
    rcr ebx, 1
    nop
    adc ebx, 0x3f
    lodsd
    nop
    adc ax, ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    pop di
    mov [di], bp
    nop
    and al, dh
    salc
    nop
    or al, [0xead6]
    shr ebx, 3
    nop
    rcr ebx, 1
    adc ebx, 0x3f
    nop
    lodsd
    adc ax, ax
    nop
    call save1
    dec byte [PASS]
    jnz C62
; case 63
    mov word [CUR], T + 4032
    mov byte [PASS], 2
C63:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov dh, [0xecdc]
    nop
    jmp short $+2
    times 2 nop
    cmp edx, ebx
    nop
    jmp short $+2
    times 2 nop
    mov ecx, edx
    nop
    jmp short $+2
    times 2 nop
    xadd cl, ch
    nop
    jmp short $+2
    times 2 nop
    mov ebp, ecx
    nop
    jmp short $+2
    times 2 nop
    mov dword [bp], 0xb83a7cdb
    nop
    jmp short $+2
    times 2 nop
    movzx ebp, word [bp+si]
    nop
    jmp short $+2
    times 2 nop
    mul al
    nop
    jmp short $+2
    times 2 nop
    xadd al, dl
    nop
    jmp short $+2
    times 2 nop
    inc ah
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov dh, [0xecdc]
    cmp edx, ebx
    mov ecx, edx
    xadd cl, ch
    mov ebp, ecx
    mov dword [bp], 0xb83a7cdb
    movzx ebp, word [bp+si]
    mul al
    xadd al, dl
    inc ah
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov dh, [0xecdc]
    nop
    cmp edx, ebx
    mov ecx, edx
    nop
    xadd cl, ch
    mov ebp, ecx
    nop
    mov dword [bp], 0xb83a7cdb
    movzx ebp, word [bp+si]
    nop
    mul al
    xadd al, dl
    nop
    inc ah
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov dh, [0xecdc]
    cmp edx, ebx
    nop
    mov ecx, edx
    xadd cl, ch
    nop
    mov ebp, ecx
    mov dword [bp], 0xb83a7cdb
    nop
    movzx ebp, word [bp+si]
    mul al
    nop
    xadd al, dl
    inc ah
    nop
    call save1
    dec byte [PASS]
    jnz C63
; case 64
    mov word [CUR], T + 4096
    mov byte [PASS], 2
C64:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xchg bl, cl
    nop
    jmp short $+2
    times 2 nop
    xadd bl, ah
    nop
    jmp short $+2
    times 2 nop
    sbb eax, eax
    nop
    jmp short $+2
    times 2 nop
    imul al
    nop
    jmp short $+2
    times 2 nop
    mov [bx+si+0x5bdc], ax
    nop
    jmp short $+2
    times 2 nop
    neg al
    nop
    jmp short $+2
    times 2 nop
    and ah, 0x50
    nop
    jmp short $+2
    times 2 nop
    cmp eax, [bp]
    nop
    jmp short $+2
    times 2 nop
    movsx eax, ax
    nop
    jmp short $+2
    times 2 nop
    aas
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xchg bl, cl
    xadd bl, ah
    sbb eax, eax
    imul al
    mov [bx+si+0x5bdc], ax
    neg al
    and ah, 0x50
    cmp eax, [bp]
    movsx eax, ax
    aas
    call save1
    align 16, nop
    times 13 nop
    call setup
    xchg bl, cl
    nop
    xadd bl, ah
    sbb eax, eax
    nop
    imul al
    mov [bx+si+0x5bdc], ax
    nop
    neg al
    and ah, 0x50
    nop
    cmp eax, [bp]
    movsx eax, ax
    nop
    aas
    call save1
    align 16, nop
    times 13 nop
    call setup
    xchg bl, cl
    xadd bl, ah
    nop
    sbb eax, eax
    imul al
    nop
    mov [bx+si+0x5bdc], ax
    neg al
    nop
    and ah, 0x50
    cmp eax, [bp]
    nop
    movsx eax, ax
    aas
    nop
    call save1
    dec byte [PASS]
    jnz C64
; case 65
    mov word [CUR], T + 4160
    mov byte [PASS], 2
C65:
    call setup
    nop
    jmp short $+2
    times 2 nop
    aam 36
    nop
    jmp short $+2
    times 2 nop
    xor cx, ax
    nop
    jmp short $+2
    times 2 nop
    cmp ax, [0xee9a]
    nop
    jmp short $+2
    times 2 nop
    lodsb
    nop
    jmp short $+2
    times 2 nop
    sbb eax, eax
    nop
    jmp short $+2
    times 2 nop
    cwde
    nop
    jmp short $+2
    times 2 nop
    mov [bp+98], eax
    nop
    jmp short $+2
    times 2 nop
    salc
    nop
    jmp short $+2
    times 2 nop
    lea bp, [0xd6ea]
    nop
    jmp short $+2
    times 2 nop
    mov ch, bl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    aam 36
    xor cx, ax
    cmp ax, [0xee9a]
    lodsb
    sbb eax, eax
    cwde
    mov [bp+98], eax
    salc
    lea bp, [0xd6ea]
    mov ch, bl
    call save1
    align 16, nop
    times 13 nop
    call setup
    aam 36
    nop
    xor cx, ax
    cmp ax, [0xee9a]
    nop
    lodsb
    sbb eax, eax
    nop
    cwde
    mov [bp+98], eax
    nop
    salc
    lea bp, [0xd6ea]
    nop
    mov ch, bl
    call save1
    align 16, nop
    times 13 nop
    call setup
    aam 36
    xor cx, ax
    nop
    cmp ax, [0xee9a]
    lodsb
    nop
    sbb eax, eax
    cwde
    nop
    mov [bp+98], eax
    salc
    nop
    lea bp, [0xd6ea]
    mov ch, bl
    nop
    call save1
    dec byte [PASS]
    jnz C65
; case 66
    mov word [CUR], T + 4224
    mov byte [PASS], 2
C66:
    call setup
    nop
    jmp short $+2
    times 2 nop
    neg ch
    nop
    jmp short $+2
    times 2 nop
    inc eax
    nop
    jmp short $+2
    times 2 nop
    daa
    nop
    jmp short $+2
    times 2 nop
    neg ah
    nop
    jmp short $+2
    times 2 nop
    and eax, 0x3a
    nop
    jmp short $+2
    times 2 nop
    mov ebp, esi
    nop
    jmp short $+2
    times 2 nop
    mov bl, [bp+di]
    nop
    jmp short $+2
    times 2 nop
    pop di
    nop
    jmp short $+2
    times 2 nop
    ror cl, 1
    nop
    jmp short $+2
    times 2 nop
    xadd dl, ch
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    neg ch
    inc eax
    daa
    neg ah
    and eax, 0x3a
    mov ebp, esi
    mov bl, [bp+di]
    pop di
    ror cl, 1
    xadd dl, ch
    call save1
    align 16, nop
    times 13 nop
    call setup
    neg ch
    nop
    inc eax
    daa
    nop
    neg ah
    and eax, 0x3a
    nop
    mov ebp, esi
    mov bl, [bp+di]
    nop
    pop di
    ror cl, 1
    nop
    xadd dl, ch
    call save1
    align 16, nop
    times 13 nop
    call setup
    neg ch
    inc eax
    nop
    daa
    neg ah
    nop
    and eax, 0x3a
    mov ebp, esi
    nop
    mov bl, [bp+di]
    pop di
    nop
    ror cl, 1
    xadd dl, ch
    nop
    call save1
    dec byte [PASS]
    jnz C66
; case 67
    mov word [CUR], T + 4288
    mov byte [PASS], 2
C67:
    call setup
    nop
    jmp short $+2
    times 2 nop
    pop di
    nop
    jmp short $+2
    times 2 nop
    neg bh
    nop
    jmp short $+2
    times 2 nop
    aad
    nop
    jmp short $+2
    times 2 nop
    cdq
    nop
    jmp short $+2
    times 2 nop
    jz short $+3
    inc cx
    nop
    jmp short $+2
    times 2 nop
    or cx, cx
    nop
    jmp short $+2
    times 2 nop
    add cl, ch
    nop
    jmp short $+2
    times 2 nop
    lea cx, [bp+si]
    nop
    jmp short $+2
    times 2 nop
    cmpxchg ecx, edx
    nop
    jmp short $+2
    times 2 nop
    sbb ebx, eax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    pop di
    neg bh
    aad
    cdq
    jz short $+3
    inc cx
    or cx, cx
    add cl, ch
    lea cx, [bp+si]
    cmpxchg ecx, edx
    sbb ebx, eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    pop di
    nop
    neg bh
    aad
    nop
    cdq
    jz short $+3
    inc cx
    nop
    or cx, cx
    add cl, ch
    nop
    lea cx, [bp+si]
    cmpxchg ecx, edx
    nop
    sbb ebx, eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    pop di
    neg bh
    nop
    aad
    cdq
    nop
    jz short $+3
    inc cx
    or cx, cx
    nop
    add cl, ch
    lea cx, [bp+si]
    nop
    cmpxchg ecx, edx
    sbb ebx, eax
    nop
    call save1
    dec byte [PASS]
    jnz C67
; case 68
    mov word [CUR], T + 4352
    mov byte [PASS], 2
C68:
    call setup
    nop
    jmp short $+2
    times 2 nop
    jbe short $+3
    inc di
    nop
    jmp short $+2
    times 2 nop
    sbb cl, cl
    nop
    jmp short $+2
    times 2 nop
    adc [bp+si], cx
    nop
    jmp short $+2
    times 2 nop
    neg ch
    nop
    jmp short $+2
    times 2 nop
    sbb ch, cl
    nop
    jmp short $+2
    times 2 nop
    movzx ebx, cl
    nop
    jmp short $+2
    times 2 nop
    pop bp
    nop
    jmp short $+2
    times 2 nop
    sub byte [bp], 0x22
    nop
    jmp short $+2
    times 2 nop
    clc
    nop
    jmp short $+2
    times 2 nop
    aas
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    jbe short $+3
    inc di
    sbb cl, cl
    adc [bp+si], cx
    neg ch
    sbb ch, cl
    movzx ebx, cl
    pop bp
    sub byte [bp], 0x22
    clc
    aas
    call save1
    align 16, nop
    times 13 nop
    call setup
    jbe short $+3
    inc di
    nop
    sbb cl, cl
    adc [bp+si], cx
    nop
    neg ch
    sbb ch, cl
    nop
    movzx ebx, cl
    pop bp
    nop
    sub byte [bp], 0x22
    clc
    nop
    aas
    call save1
    align 16, nop
    times 13 nop
    call setup
    jbe short $+3
    inc di
    sbb cl, cl
    nop
    adc [bp+si], cx
    neg ch
    nop
    sbb ch, cl
    movzx ebx, cl
    nop
    pop bp
    sub byte [bp], 0x22
    nop
    clc
    aas
    nop
    call save1
    dec byte [PASS]
    jnz C68
; case 69
    mov word [CUR], T + 4416
    mov byte [PASS], 2
C69:
    call setup
    nop
    jmp short $+2
    times 2 nop
    movsx ecx, ah
    nop
    jmp short $+2
    times 2 nop
    or word [0x6f03], 0x37
    nop
    jmp short $+2
    times 2 nop
    mul cx
    nop
    jmp short $+2
    times 2 nop
    xadd ax, dx
    nop
    jmp short $+2
    times 2 nop
    shrd ax, bx, 10
    nop
    jmp short $+2
    times 2 nop
    cmpxchg ax, cx
    nop
    jmp short $+2
    times 2 nop
    mov bl, [0xe2f5]
    nop
    jmp short $+2
    times 2 nop
    movsx ebx, byte [bp+si+0x9cfc]
    nop
    jmp short $+2
    times 2 nop
    bsf ecx, eax
    nop
    jmp short $+2
    times 2 nop
    rcl ebx, cl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    movsx ecx, ah
    or word [0x6f03], 0x37
    mul cx
    xadd ax, dx
    shrd ax, bx, 10
    cmpxchg ax, cx
    mov bl, [0xe2f5]
    movsx ebx, byte [bp+si+0x9cfc]
    bsf ecx, eax
    rcl ebx, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    movsx ecx, ah
    nop
    or word [0x6f03], 0x37
    mul cx
    nop
    xadd ax, dx
    shrd ax, bx, 10
    nop
    cmpxchg ax, cx
    mov bl, [0xe2f5]
    nop
    movsx ebx, byte [bp+si+0x9cfc]
    bsf ecx, eax
    nop
    rcl ebx, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    movsx ecx, ah
    or word [0x6f03], 0x37
    nop
    mul cx
    xadd ax, dx
    nop
    shrd ax, bx, 10
    cmpxchg ax, cx
    nop
    mov bl, [0xe2f5]
    movsx ebx, byte [bp+si+0x9cfc]
    nop
    bsf ecx, eax
    rcl ebx, cl
    nop
    call save1
    dec byte [PASS]
    jnz C69
; case 70
    mov word [CUR], T + 4480
    mov byte [PASS], 2
C70:
    call setup
    nop
    jmp short $+2
    times 2 nop
    shr cl, 2
    nop
    jmp short $+2
    times 2 nop
    sar ecx, 1
    nop
    jmp short $+2
    times 2 nop
    not ecx
    nop
    jmp short $+2
    times 2 nop
    cmp ecx, 0x5a
    nop
    jmp short $+2
    times 2 nop
    add cx, bp
    nop
    jmp short $+2
    times 2 nop
    aam
    nop
    jmp short $+2
    times 2 nop
    imul eax, eax
    nop
    jmp short $+2
    times 2 nop
    movzx ebp, byte [0xa9fc]
    nop
    jmp short $+2
    times 2 nop
    push word [bp]
    nop
    jmp short $+2
    times 2 nop
    aad
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    shr cl, 2
    sar ecx, 1
    not ecx
    cmp ecx, 0x5a
    add cx, bp
    aam
    imul eax, eax
    movzx ebp, byte [0xa9fc]
    push word [bp]
    aad
    call save1
    align 16, nop
    times 13 nop
    call setup
    shr cl, 2
    nop
    sar ecx, 1
    not ecx
    nop
    cmp ecx, 0x5a
    add cx, bp
    nop
    aam
    imul eax, eax
    nop
    movzx ebp, byte [0xa9fc]
    push word [bp]
    nop
    aad
    call save1
    align 16, nop
    times 13 nop
    call setup
    shr cl, 2
    sar ecx, 1
    nop
    not ecx
    cmp ecx, 0x5a
    nop
    add cx, bp
    aam
    nop
    imul eax, eax
    movzx ebp, byte [0xa9fc]
    nop
    push word [bp]
    aad
    nop
    call save1
    dec byte [PASS]
    jnz C70
; case 71
    mov word [CUR], T + 4544
    mov byte [PASS], 2
C71:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xadd dl, al
    nop
    jmp short $+2
    times 2 nop
    push dx
    nop
    jmp short $+2
    times 2 nop
    lahf
    nop
    jmp short $+2
    times 2 nop
    movsx eax, byte [bp+si+0x3d17]
    nop
    jmp short $+2
    times 2 nop
    adc [bx+di], eax
    nop
    jmp short $+2
    times 2 nop
    mov eax, 0x33da1fa5
    nop
    jmp short $+2
    times 2 nop
    btc ax, ax
    nop
    jmp short $+2
    times 2 nop
    shld ax, si, 15
    nop
    jmp short $+2
    times 2 nop
    mov ah, [0xa145]
    nop
    jmp short $+2
    times 2 nop
    mul al
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xadd dl, al
    push dx
    lahf
    movsx eax, byte [bp+si+0x3d17]
    adc [bx+di], eax
    mov eax, 0x33da1fa5
    btc ax, ax
    shld ax, si, 15
    mov ah, [0xa145]
    mul al
    call save1
    align 16, nop
    times 13 nop
    call setup
    xadd dl, al
    nop
    push dx
    lahf
    nop
    movsx eax, byte [bp+si+0x3d17]
    adc [bx+di], eax
    nop
    mov eax, 0x33da1fa5
    btc ax, ax
    nop
    shld ax, si, 15
    mov ah, [0xa145]
    nop
    mul al
    call save1
    align 16, nop
    times 13 nop
    call setup
    xadd dl, al
    push dx
    nop
    lahf
    movsx eax, byte [bp+si+0x3d17]
    nop
    adc [bx+di], eax
    mov eax, 0x33da1fa5
    nop
    btc ax, ax
    shld ax, si, 15
    nop
    mov ah, [0xa145]
    mul al
    nop
    call save1
    dec byte [PASS]
    jnz C71
; case 72
    mov word [CUR], T + 4608
    mov byte [PASS], 2
C72:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov [bp+di], cl
    nop
    jmp short $+2
    times 2 nop
    aam 26
    nop
    jmp short $+2
    times 2 nop
    shr eax, cl
    nop
    jmp short $+2
    times 2 nop
    xchg ax, di
    nop
    jmp short $+2
    times 2 nop
    aaa
    nop
    jmp short $+2
    times 2 nop
    mov ah, al
    nop
    jmp short $+2
    times 2 nop
    lahf
    nop
    jmp short $+2
    times 2 nop
    xadd ah, al
    nop
    jmp short $+2
    times 2 nop
    sub [bx], al
    nop
    jmp short $+2
    times 2 nop
    lea ax, [bp+si-114]
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov [bp+di], cl
    aam 26
    shr eax, cl
    xchg ax, di
    aaa
    mov ah, al
    lahf
    xadd ah, al
    sub [bx], al
    lea ax, [bp+si-114]
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [bp+di], cl
    nop
    aam 26
    shr eax, cl
    nop
    xchg ax, di
    aaa
    nop
    mov ah, al
    lahf
    nop
    xadd ah, al
    sub [bx], al
    nop
    lea ax, [bp+si-114]
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [bp+di], cl
    aam 26
    nop
    shr eax, cl
    xchg ax, di
    nop
    aaa
    mov ah, al
    nop
    lahf
    xadd ah, al
    nop
    sub [bx], al
    lea ax, [bp+si-114]
    nop
    call save1
    dec byte [PASS]
    jnz C72
; case 73
    mov word [CUR], T + 4672
    mov byte [PASS], 2
C73:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xchg eax, edi
    nop
    jmp short $+2
    times 2 nop
    sbb al, al
    nop
    jmp short $+2
    times 2 nop
    inc ah
    nop
    jmp short $+2
    times 2 nop
    salc
    nop
    jmp short $+2
    times 2 nop
    rcl eax, 1
    nop
    jmp short $+2
    times 2 nop
    xadd ax, di
    nop
    jmp short $+2
    times 2 nop
    movzx si, ch
    nop
    jmp short $+2
    times 2 nop
    imul esi
    nop
    jmp short $+2
    times 2 nop
    bswap eax
    nop
    jmp short $+2
    times 2 nop
    setz ah
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xchg eax, edi
    sbb al, al
    inc ah
    salc
    rcl eax, 1
    xadd ax, di
    movzx si, ch
    imul esi
    bswap eax
    setz ah
    call save1
    align 16, nop
    times 13 nop
    call setup
    xchg eax, edi
    nop
    sbb al, al
    inc ah
    nop
    salc
    rcl eax, 1
    nop
    xadd ax, di
    movzx si, ch
    nop
    imul esi
    bswap eax
    nop
    setz ah
    call save1
    align 16, nop
    times 13 nop
    call setup
    xchg eax, edi
    sbb al, al
    nop
    inc ah
    salc
    nop
    rcl eax, 1
    xadd ax, di
    nop
    movzx si, ch
    imul esi
    nop
    bswap eax
    setz ah
    nop
    call save1
    dec byte [PASS]
    jnz C73
; case 74
    mov word [CUR], T + 4736
    mov byte [PASS], 2
C74:
    call setup
    nop
    jmp short $+2
    times 2 nop
    dec bl
    nop
    jmp short $+2
    times 2 nop
    or ebx, [bx+si]
    nop
    jmp short $+2
    times 2 nop
    sar bh, cl
    nop
    jmp short $+2
    times 2 nop
    not eax
    nop
    jmp short $+2
    times 2 nop
    aam 74
    nop
    jmp short $+2
    times 2 nop
    shrd eax, esi, 13
    nop
    jmp short $+2
    times 2 nop
    cmpxchg ah, bl
    nop
    jmp short $+2
    times 2 nop
    xadd ebx, ecx
    nop
    jmp short $+2
    times 2 nop
    inc cl
    nop
    jmp short $+2
    times 2 nop
    movsx esi, cx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    dec bl
    or ebx, [bx+si]
    sar bh, cl
    not eax
    aam 74
    shrd eax, esi, 13
    cmpxchg ah, bl
    xadd ebx, ecx
    inc cl
    movsx esi, cx
    call save1
    align 16, nop
    times 13 nop
    call setup
    dec bl
    nop
    or ebx, [bx+si]
    sar bh, cl
    nop
    not eax
    aam 74
    nop
    shrd eax, esi, 13
    cmpxchg ah, bl
    nop
    xadd ebx, ecx
    inc cl
    nop
    movsx esi, cx
    call save1
    align 16, nop
    times 13 nop
    call setup
    dec bl
    or ebx, [bx+si]
    nop
    sar bh, cl
    not eax
    nop
    aam 74
    shrd eax, esi, 13
    nop
    cmpxchg ah, bl
    xadd ebx, ecx
    nop
    inc cl
    movsx esi, cx
    nop
    call save1
    dec byte [PASS]
    jnz C74
; case 75
    mov word [CUR], T + 4800
    mov byte [PASS], 2
C75:
    call setup
    nop
    jmp short $+2
    times 2 nop
    neg edi
    nop
    jmp short $+2
    times 2 nop
    sets bh
    nop
    jmp short $+2
    times 2 nop
    and bh, bl
    nop
    jmp short $+2
    times 2 nop
    mov [bp+si], bx
    nop
    jmp short $+2
    times 2 nop
    inc al
    nop
    jmp short $+2
    times 2 nop
    cmpxchg dl, dl
    nop
    jmp short $+2
    times 2 nop
    mov bl, [0xe8c1]
    nop
    jmp short $+2
    times 2 nop
    shl ebx, cl
    nop
    jmp short $+2
    times 2 nop
    inc bl
    nop
    jmp short $+2
    times 2 nop
    aad
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    neg edi
    sets bh
    and bh, bl
    mov [bp+si], bx
    inc al
    cmpxchg dl, dl
    mov bl, [0xe8c1]
    shl ebx, cl
    inc bl
    aad
    call save1
    align 16, nop
    times 13 nop
    call setup
    neg edi
    nop
    sets bh
    and bh, bl
    nop
    mov [bp+si], bx
    inc al
    nop
    cmpxchg dl, dl
    mov bl, [0xe8c1]
    nop
    shl ebx, cl
    inc bl
    nop
    aad
    call save1
    align 16, nop
    times 13 nop
    call setup
    neg edi
    sets bh
    nop
    and bh, bl
    mov [bp+si], bx
    nop
    inc al
    cmpxchg dl, dl
    nop
    mov bl, [0xe8c1]
    shl ebx, cl
    nop
    inc bl
    aad
    nop
    call save1
    dec byte [PASS]
    jnz C75
; case 76
    mov word [CUR], T + 4864
    mov byte [PASS], 2
C76:
    call setup
    nop
    jmp short $+2
    times 2 nop
    and di, si
    nop
    jmp short $+2
    times 2 nop
    mov [bx+di], si
    nop
    jmp short $+2
    times 2 nop
    movsx ebp, al
    nop
    jmp short $+2
    times 2 nop
    stosd
    nop
    jmp short $+2
    times 2 nop
    movzx ebp, dl
    nop
    jmp short $+2
    times 2 nop
    cmpxchg esi, ebp
    nop
    jmp short $+2
    times 2 nop
    cmp bh, [bx+si]
    nop
    jmp short $+2
    times 2 nop
    movsx esi, byte [0xe232]
    nop
    jmp short $+2
    times 2 nop
    or bx, 0xfb8a
    nop
    jmp short $+2
    times 2 nop
    shld ebx, ebx, 3
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    and di, si
    mov [bx+di], si
    movsx ebp, al
    stosd
    movzx ebp, dl
    cmpxchg esi, ebp
    cmp bh, [bx+si]
    movsx esi, byte [0xe232]
    or bx, 0xfb8a
    shld ebx, ebx, 3
    call save1
    align 16, nop
    times 13 nop
    call setup
    and di, si
    nop
    mov [bx+di], si
    movsx ebp, al
    nop
    stosd
    movzx ebp, dl
    nop
    cmpxchg esi, ebp
    cmp bh, [bx+si]
    nop
    movsx esi, byte [0xe232]
    or bx, 0xfb8a
    nop
    shld ebx, ebx, 3
    call save1
    align 16, nop
    times 13 nop
    call setup
    and di, si
    mov [bx+di], si
    nop
    movsx ebp, al
    stosd
    nop
    movzx ebp, dl
    cmpxchg esi, ebp
    nop
    cmp bh, [bx+si]
    movsx esi, byte [0xe232]
    nop
    or bx, 0xfb8a
    shld ebx, ebx, 3
    nop
    call save1
    dec byte [PASS]
    jnz C76
; case 77
    mov word [CUR], T + 4928
    mov byte [PASS], 2
C77:
    call setup
    nop
    jmp short $+2
    times 2 nop
    movsd
    nop
    jmp short $+2
    times 2 nop
    shrd esi, esi, 11
    nop
    jmp short $+2
    times 2 nop
    not esi
    nop
    jmp short $+2
    times 2 nop
    imul cx, ax
    nop
    jmp short $+2
    times 2 nop
    sbb ecx, ecx
    nop
    jmp short $+2
    times 2 nop
    rol cl, 1
    nop
    jmp short $+2
    times 2 nop
    neg ecx
    nop
    jmp short $+2
    times 2 nop
    xor cx, 0x33
    nop
    jmp short $+2
    times 2 nop
    sahf
    nop
    jmp short $+2
    times 2 nop
    salc
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    movsd
    shrd esi, esi, 11
    not esi
    imul cx, ax
    sbb ecx, ecx
    rol cl, 1
    neg ecx
    xor cx, 0x33
    sahf
    salc
    call save1
    align 16, nop
    times 13 nop
    call setup
    movsd
    nop
    shrd esi, esi, 11
    not esi
    nop
    imul cx, ax
    sbb ecx, ecx
    nop
    rol cl, 1
    neg ecx
    nop
    xor cx, 0x33
    sahf
    nop
    salc
    call save1
    align 16, nop
    times 13 nop
    call setup
    movsd
    shrd esi, esi, 11
    nop
    not esi
    imul cx, ax
    nop
    sbb ecx, ecx
    rol cl, 1
    nop
    neg ecx
    xor cx, 0x33
    nop
    sahf
    salc
    nop
    call save1
    dec byte [PASS]
    jnz C77
; case 78
    mov word [CUR], T + 4992
    mov byte [PASS], 2
C78:
    call setup
    nop
    jmp short $+2
    times 2 nop
    rcr di, cl
    nop
    jmp short $+2
    times 2 nop
    movsx dx, dl
    nop
    jmp short $+2
    times 2 nop
    inc dx
    nop
    jmp short $+2
    times 2 nop
    imul edx
    nop
    jmp short $+2
    times 2 nop
    cmpxchg ax, si
    nop
    jmp short $+2
    times 2 nop
    mov ax, si
    nop
    jmp short $+2
    times 2 nop
    xlatb
    nop
    jmp short $+2
    times 2 nop
    rol al, cl
    nop
    jmp short $+2
    times 2 nop
    mov [0x267f], ah
    nop
    jmp short $+2
    times 2 nop
    mov bp, si
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    rcr di, cl
    movsx dx, dl
    inc dx
    imul edx
    cmpxchg ax, si
    mov ax, si
    xlatb
    rol al, cl
    mov [0x267f], ah
    mov bp, si
    call save1
    align 16, nop
    times 13 nop
    call setup
    rcr di, cl
    nop
    movsx dx, dl
    inc dx
    nop
    imul edx
    cmpxchg ax, si
    nop
    mov ax, si
    xlatb
    nop
    rol al, cl
    mov [0x267f], ah
    nop
    mov bp, si
    call save1
    align 16, nop
    times 13 nop
    call setup
    rcr di, cl
    movsx dx, dl
    nop
    inc dx
    imul edx
    nop
    cmpxchg ax, si
    mov ax, si
    nop
    xlatb
    rol al, cl
    nop
    mov [0x267f], ah
    mov bp, si
    nop
    call save1
    dec byte [PASS]
    jnz C78
; case 79
    mov word [CUR], T + 5056
    mov byte [PASS], 2
C79:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov [bx+di], bh
    nop
    jmp short $+2
    times 2 nop
    sbb [0x767e], ax
    nop
    jmp short $+2
    times 2 nop
    rcr cx, 1
    nop
    jmp short $+2
    times 2 nop
    mov cl, [si]
    nop
    jmp short $+2
    times 2 nop
    shld ecx, eax, 11
    nop
    jmp short $+2
    times 2 nop
    sbb cx, cx
    nop
    jmp short $+2
    times 2 nop
    movzx ebp, word [bx+di+28]
    nop
    jmp short $+2
    times 2 nop
    movzx ebx, ch
    nop
    jmp short $+2
    times 2 nop
    sbb bh, bl
    nop
    jmp short $+2
    times 2 nop
    mov bl, bh
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov [bx+di], bh
    sbb [0x767e], ax
    rcr cx, 1
    mov cl, [si]
    shld ecx, eax, 11
    sbb cx, cx
    movzx ebp, word [bx+di+28]
    movzx ebx, ch
    sbb bh, bl
    mov bl, bh
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [bx+di], bh
    nop
    sbb [0x767e], ax
    rcr cx, 1
    nop
    mov cl, [si]
    shld ecx, eax, 11
    nop
    sbb cx, cx
    movzx ebp, word [bx+di+28]
    nop
    movzx ebx, ch
    sbb bh, bl
    nop
    mov bl, bh
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [bx+di], bh
    sbb [0x767e], ax
    nop
    rcr cx, 1
    mov cl, [si]
    nop
    shld ecx, eax, 11
    sbb cx, cx
    nop
    movzx ebp, word [bx+di+28]
    movzx ebx, ch
    nop
    sbb bh, bl
    mov bl, bh
    nop
    call save1
    dec byte [PASS]
    jnz C79
; case 80
    mov word [CUR], T + 5120
    mov byte [PASS], 2
C80:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov ebx, 0xa8a58ae5
    nop
    jmp short $+2
    times 2 nop
    mov [bx+si], dl
    nop
    jmp short $+2
    times 2 nop
    xchg ebx, ecx
    nop
    jmp short $+2
    times 2 nop
    mov [bx], cl
    nop
    jmp short $+2
    times 2 nop
    sub bh, bh
    nop
    jmp short $+2
    times 2 nop
    cmp bx, 0x64af
    nop
    jmp short $+2
    times 2 nop
    ror ebx, cl
    nop
    jmp short $+2
    times 2 nop
    dec bh
    nop
    jmp short $+2
    times 2 nop
    shrd ebx, ebx, 2
    nop
    jmp short $+2
    times 2 nop
    rcl ebx, 1
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov ebx, 0xa8a58ae5
    mov [bx+si], dl
    xchg ebx, ecx
    mov [bx], cl
    sub bh, bh
    cmp bx, 0x64af
    ror ebx, cl
    dec bh
    shrd ebx, ebx, 2
    rcl ebx, 1
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov ebx, 0xa8a58ae5
    nop
    mov [bx+si], dl
    xchg ebx, ecx
    nop
    mov [bx], cl
    sub bh, bh
    nop
    cmp bx, 0x64af
    ror ebx, cl
    nop
    dec bh
    shrd ebx, ebx, 2
    nop
    rcl ebx, 1
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov ebx, 0xa8a58ae5
    mov [bx+si], dl
    nop
    xchg ebx, ecx
    mov [bx], cl
    nop
    sub bh, bh
    cmp bx, 0x64af
    nop
    ror ebx, cl
    dec bh
    nop
    shrd ebx, ebx, 2
    rcl ebx, 1
    nop
    call save1
    dec byte [PASS]
    jnz C80
; case 81
    mov word [CUR], T + 5184
    mov byte [PASS], 2
C81:
    call setup
    nop
    jmp short $+2
    times 2 nop
    sar bp, cl
    nop
    jmp short $+2
    times 2 nop
    mov di, bp
    nop
    jmp short $+2
    times 2 nop
    push word [bp+di+0x1382]
    nop
    jmp short $+2
    times 2 nop
    mov ch, 0x9d
    nop
    jmp short $+2
    times 2 nop
    sbb cx, 0x1
    nop
    jmp short $+2
    times 2 nop
    lodsb
    nop
    jmp short $+2
    times 2 nop
    clc
    nop
    jmp short $+2
    times 2 nop
    mov ah, [bx+si+0x476a]
    nop
    jmp short $+2
    times 2 nop
    adc bl, [0x7c1b]
    nop
    jmp short $+2
    times 2 nop
    rcl bl, 1
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    sar bp, cl
    mov di, bp
    push word [bp+di+0x1382]
    mov ch, 0x9d
    sbb cx, 0x1
    lodsb
    clc
    mov ah, [bx+si+0x476a]
    adc bl, [0x7c1b]
    rcl bl, 1
    call save1
    align 16, nop
    times 13 nop
    call setup
    sar bp, cl
    nop
    mov di, bp
    push word [bp+di+0x1382]
    nop
    mov ch, 0x9d
    sbb cx, 0x1
    nop
    lodsb
    clc
    nop
    mov ah, [bx+si+0x476a]
    adc bl, [0x7c1b]
    nop
    rcl bl, 1
    call save1
    align 16, nop
    times 13 nop
    call setup
    sar bp, cl
    mov di, bp
    nop
    push word [bp+di+0x1382]
    mov ch, 0x9d
    nop
    sbb cx, 0x1
    lodsb
    nop
    clc
    mov ah, [bx+si+0x476a]
    nop
    adc bl, [0x7c1b]
    rcl bl, 1
    nop
    call save1
    dec byte [PASS]
    jnz C81
; case 82
    mov word [CUR], T + 5248
    mov byte [PASS], 2
C82:
    call setup
    nop
    jmp short $+2
    times 2 nop
    sub si, di
    nop
    jmp short $+2
    times 2 nop
    sbb ah, [0xb56f]
    nop
    jmp short $+2
    times 2 nop
    mov eax, [0xc8e8]
    nop
    jmp short $+2
    times 2 nop
    not ax
    nop
    jmp short $+2
    times 2 nop
    rcl eax, 1
    nop
    jmp short $+2
    times 2 nop
    sar eax, 2
    nop
    jmp short $+2
    times 2 nop
    and ah, [0xe510]
    nop
    jmp short $+2
    times 2 nop
    sbb ah, al
    nop
    jmp short $+2
    times 2 nop
    mov ax, bp
    nop
    jmp short $+2
    times 2 nop
    xchg al, cl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    sub si, di
    sbb ah, [0xb56f]
    mov eax, [0xc8e8]
    not ax
    rcl eax, 1
    sar eax, 2
    and ah, [0xe510]
    sbb ah, al
    mov ax, bp
    xchg al, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    sub si, di
    nop
    sbb ah, [0xb56f]
    mov eax, [0xc8e8]
    nop
    not ax
    rcl eax, 1
    nop
    sar eax, 2
    and ah, [0xe510]
    nop
    sbb ah, al
    mov ax, bp
    nop
    xchg al, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    sub si, di
    sbb ah, [0xb56f]
    nop
    mov eax, [0xc8e8]
    not ax
    nop
    rcl eax, 1
    sar eax, 2
    nop
    and ah, [0xe510]
    sbb ah, al
    nop
    mov ax, bp
    xchg al, cl
    nop
    call save1
    dec byte [PASS]
    jnz C82
; case 83
    mov word [CUR], T + 5312
    mov byte [PASS], 2
C83:
    call setup
    nop
    jmp short $+2
    times 2 nop
    adc cx, bp
    nop
    jmp short $+2
    times 2 nop
    cmpxchg cl, cl
    nop
    jmp short $+2
    times 2 nop
    mov [bp+si], ch
    nop
    jmp short $+2
    times 2 nop
    sbb ax, ax
    nop
    jmp short $+2
    times 2 nop
    rcr ax, 3
    nop
    jmp short $+2
    times 2 nop
    shl al, cl
    nop
    jmp short $+2
    times 2 nop
    dec eax
    nop
    jmp short $+2
    times 2 nop
    or ah, ah
    nop
    jmp short $+2
    times 2 nop
    sbb al, ah
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    adc cx, bp
    cmpxchg cl, cl
    mov [bp+si], ch
    sbb ax, ax
    rcr ax, 3
    shl al, cl
    dec eax
    or ah, ah
    sbb al, ah
    lodsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    adc cx, bp
    nop
    cmpxchg cl, cl
    mov [bp+si], ch
    nop
    sbb ax, ax
    rcr ax, 3
    nop
    shl al, cl
    dec eax
    nop
    or ah, ah
    sbb al, ah
    nop
    lodsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    adc cx, bp
    cmpxchg cl, cl
    nop
    mov [bp+si], ch
    sbb ax, ax
    nop
    rcr ax, 3
    shl al, cl
    nop
    dec eax
    or ah, ah
    nop
    sbb al, ah
    lodsd
    nop
    call save1
    dec byte [PASS]
    jnz C83
; case 84
    mov word [CUR], T + 5376
    mov byte [PASS], 2
C84:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xlatb
    nop
    jmp short $+2
    times 2 nop
    cmpxchg edx, eax
    nop
    jmp short $+2
    times 2 nop
    mov cl, 0xb1
    nop
    jmp short $+2
    times 2 nop
    mov bh, ch
    nop
    jmp short $+2
    times 2 nop
    rcl bx, 3
    nop
    jmp short $+2
    times 2 nop
    adc ebx, ebx
    nop
    jmp short $+2
    times 2 nop
    lahf
    nop
    jmp short $+2
    times 2 nop
    movsb
    nop
    jmp short $+2
    times 2 nop
    xor dword [si], 0x3a
    nop
    jmp short $+2
    times 2 nop
    mov dl, [bp+si]
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xlatb
    cmpxchg edx, eax
    mov cl, 0xb1
    mov bh, ch
    rcl bx, 3
    adc ebx, ebx
    lahf
    movsb
    xor dword [si], 0x3a
    mov dl, [bp+si]
    call save1
    align 16, nop
    times 13 nop
    call setup
    xlatb
    nop
    cmpxchg edx, eax
    mov cl, 0xb1
    nop
    mov bh, ch
    rcl bx, 3
    nop
    adc ebx, ebx
    lahf
    nop
    movsb
    xor dword [si], 0x3a
    nop
    mov dl, [bp+si]
    call save1
    align 16, nop
    times 13 nop
    call setup
    xlatb
    cmpxchg edx, eax
    nop
    mov cl, 0xb1
    mov bh, ch
    nop
    rcl bx, 3
    adc ebx, ebx
    nop
    lahf
    movsb
    nop
    xor dword [si], 0x3a
    mov dl, [bp+si]
    nop
    call save1
    dec byte [PASS]
    jnz C84
; case 85
    mov word [CUR], T + 5440
    mov byte [PASS], 2
C85:
    call setup
    nop
    jmp short $+2
    times 2 nop
    push word [di]
    nop
    jmp short $+2
    times 2 nop
    adc si, di
    nop
    jmp short $+2
    times 2 nop
    mov dx, [bx+si]
    nop
    jmp short $+2
    times 2 nop
    and bh, 0x1
    nop
    jmp short $+2
    times 2 nop
    mov bx, [bx]
    nop
    jmp short $+2
    times 2 nop
    sahf
    nop
    jmp short $+2
    times 2 nop
    sub bh, 0x7f
    nop
    jmp short $+2
    times 2 nop
    mov cl, bh
    nop
    jmp short $+2
    times 2 nop
    sbb [bx+di], edi
    nop
    jmp short $+2
    times 2 nop
    xchg bx, ax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    push word [di]
    adc si, di
    mov dx, [bx+si]
    and bh, 0x1
    mov bx, [bx]
    sahf
    sub bh, 0x7f
    mov cl, bh
    sbb [bx+di], edi
    xchg bx, ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    push word [di]
    nop
    adc si, di
    mov dx, [bx+si]
    nop
    and bh, 0x1
    mov bx, [bx]
    nop
    sahf
    sub bh, 0x7f
    nop
    mov cl, bh
    sbb [bx+di], edi
    nop
    xchg bx, ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    push word [di]
    adc si, di
    nop
    mov dx, [bx+si]
    and bh, 0x1
    nop
    mov bx, [bx]
    sahf
    nop
    sub bh, 0x7f
    mov cl, bh
    nop
    sbb [bx+di], edi
    xchg bx, ax
    nop
    call save1
    dec byte [PASS]
    jnz C85
; case 86
    mov word [CUR], T + 5504
    mov byte [PASS], 2
C86:
    call setup
    nop
    jmp short $+2
    times 2 nop
    not edx
    nop
    jmp short $+2
    times 2 nop
    mov dl, [0xe031]
    nop
    jmp short $+2
    times 2 nop
    and dl, dh
    nop
    jmp short $+2
    times 2 nop
    dec dx
    nop
    jmp short $+2
    times 2 nop
    sbb edx, edx
    nop
    jmp short $+2
    times 2 nop
    movzx ebx, dl
    nop
    jmp short $+2
    times 2 nop
    push bx
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    rcl ax, 1
    nop
    jmp short $+2
    times 2 nop
    cmpxchg al, al
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    not edx
    mov dl, [0xe031]
    and dl, dh
    dec dx
    sbb edx, edx
    movzx ebx, dl
    push bx
    lodsd
    rcl ax, 1
    cmpxchg al, al
    call save1
    align 16, nop
    times 13 nop
    call setup
    not edx
    nop
    mov dl, [0xe031]
    and dl, dh
    nop
    dec dx
    sbb edx, edx
    nop
    movzx ebx, dl
    push bx
    nop
    lodsd
    rcl ax, 1
    nop
    cmpxchg al, al
    call save1
    align 16, nop
    times 13 nop
    call setup
    not edx
    mov dl, [0xe031]
    nop
    and dl, dh
    dec dx
    nop
    sbb edx, edx
    movzx ebx, dl
    nop
    push bx
    lodsd
    nop
    rcl ax, 1
    cmpxchg al, al
    nop
    call save1
    dec byte [PASS]
    jnz C86
; case 87
    mov word [CUR], T + 5568
    mov byte [PASS], 2
C87:
    call setup
    nop
    jmp short $+2
    times 2 nop
    shl esi, cl
    nop
    jmp short $+2
    times 2 nop
    mov [0x9924], esi
    nop
    jmp short $+2
    times 2 nop
    rol word [bx+si+0xa9e6], cl
    nop
    jmp short $+2
    times 2 nop
    sbb ah, ah
    nop
    jmp short $+2
    times 2 nop
    imul ax
    nop
    jmp short $+2
    times 2 nop
    rcr al, cl
    nop
    jmp short $+2
    times 2 nop
    cmpxchg al, bh
    nop
    jmp short $+2
    times 2 nop
    shl ah, 17
    nop
    jmp short $+2
    times 2 nop
    aam 15
    nop
    jmp short $+2
    times 2 nop
    btr cx, ax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    shl esi, cl
    mov [0x9924], esi
    rol word [bx+si+0xa9e6], cl
    sbb ah, ah
    imul ax
    rcr al, cl
    cmpxchg al, bh
    shl ah, 17
    aam 15
    btr cx, ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    shl esi, cl
    nop
    mov [0x9924], esi
    rol word [bx+si+0xa9e6], cl
    nop
    sbb ah, ah
    imul ax
    nop
    rcr al, cl
    cmpxchg al, bh
    nop
    shl ah, 17
    aam 15
    nop
    btr cx, ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    shl esi, cl
    mov [0x9924], esi
    nop
    rol word [bx+si+0xa9e6], cl
    sbb ah, ah
    nop
    imul ax
    rcr al, cl
    nop
    cmpxchg al, bh
    shl ah, 17
    nop
    aam 15
    btr cx, ax
    nop
    call save1
    dec byte [PASS]
    jnz C87
; case 88
    mov word [CUR], T + 5632
    mov byte [PASS], 2
C88:
    call setup
    nop
    jmp short $+2
    times 2 nop
    inc bl
    nop
    jmp short $+2
    times 2 nop
    stosb
    nop
    jmp short $+2
    times 2 nop
    add bl, 0x79
    nop
    jmp short $+2
    times 2 nop
    sets bl
    nop
    jmp short $+2
    times 2 nop
    aad 44
    nop
    jmp short $+2
    times 2 nop
    sbb al, bl
    nop
    jmp short $+2
    times 2 nop
    imul ebp, eax
    nop
    jmp short $+2
    times 2 nop
    sbb bh, dl
    nop
    jmp short $+2
    times 2 nop
    cmp bh, 0x2c
    nop
    jmp short $+2
    times 2 nop
    imul ebx, ebx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    inc bl
    stosb
    add bl, 0x79
    sets bl
    aad 44
    sbb al, bl
    imul ebp, eax
    sbb bh, dl
    cmp bh, 0x2c
    imul ebx, ebx
    call save1
    align 16, nop
    times 13 nop
    call setup
    inc bl
    nop
    stosb
    add bl, 0x79
    nop
    sets bl
    aad 44
    nop
    sbb al, bl
    imul ebp, eax
    nop
    sbb bh, dl
    cmp bh, 0x2c
    nop
    imul ebx, ebx
    call save1
    align 16, nop
    times 13 nop
    call setup
    inc bl
    stosb
    nop
    add bl, 0x79
    sets bl
    nop
    aad 44
    sbb al, bl
    nop
    imul ebp, eax
    sbb bh, dl
    nop
    cmp bh, 0x2c
    imul ebx, ebx
    nop
    call save1
    dec byte [PASS]
    jnz C88
; case 89
    mov word [CUR], T + 5696
    mov byte [PASS], 2
C89:
    call setup
    nop
    jmp short $+2
    times 2 nop
    imul si, di
    nop
    jmp short $+2
    times 2 nop
    aam 19
    nop
    jmp short $+2
    times 2 nop
    ror ax, 26
    nop
    jmp short $+2
    times 2 nop
    mov ax, [bx]
    nop
    jmp short $+2
    times 2 nop
    sub eax, 0x7f
    nop
    jmp short $+2
    times 2 nop
    movzx eax, ah
    nop
    jmp short $+2
    times 2 nop
    xadd cl, bh
    nop
    jmp short $+2
    times 2 nop
    adc dl, bl
    nop
    jmp short $+2
    times 2 nop
    setnc dl
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    imul si, di
    aam 19
    ror ax, 26
    mov ax, [bx]
    sub eax, 0x7f
    movzx eax, ah
    xadd cl, bh
    adc dl, bl
    setnc dl
    lodsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    imul si, di
    nop
    aam 19
    ror ax, 26
    nop
    mov ax, [bx]
    sub eax, 0x7f
    nop
    movzx eax, ah
    xadd cl, bh
    nop
    adc dl, bl
    setnc dl
    nop
    lodsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    imul si, di
    aam 19
    nop
    ror ax, 26
    mov ax, [bx]
    nop
    sub eax, 0x7f
    movzx eax, ah
    nop
    xadd cl, bh
    adc dl, bl
    nop
    setnc dl
    lodsd
    nop
    call save1
    dec byte [PASS]
    jnz C89
; case 90
    mov word [CUR], T + 5760
    mov byte [PASS], 2
C90:
    call setup
    nop
    jmp short $+2
    times 2 nop
    sar si, 3
    nop
    jmp short $+2
    times 2 nop
    setz dh
    nop
    jmp short $+2
    times 2 nop
    shr dx, cl
    nop
    jmp short $+2
    times 2 nop
    imul dl
    nop
    jmp short $+2
    times 2 nop
    imul al
    nop
    jmp short $+2
    times 2 nop
    lodsb
    nop
    jmp short $+2
    times 2 nop
    sbb ch, dh
    nop
    jmp short $+2
    times 2 nop
    clc
    nop
    jmp short $+2
    times 2 nop
    sar ch, 1
    nop
    jmp short $+2
    times 2 nop
    cmpxchg cx, si
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    sar si, 3
    setz dh
    shr dx, cl
    imul dl
    imul al
    lodsb
    sbb ch, dh
    clc
    sar ch, 1
    cmpxchg cx, si
    call save1
    align 16, nop
    times 13 nop
    call setup
    sar si, 3
    nop
    setz dh
    shr dx, cl
    nop
    imul dl
    imul al
    nop
    lodsb
    sbb ch, dh
    nop
    clc
    sar ch, 1
    nop
    cmpxchg cx, si
    call save1
    align 16, nop
    times 13 nop
    call setup
    sar si, 3
    setz dh
    nop
    shr dx, cl
    imul dl
    nop
    imul al
    lodsb
    nop
    sbb ch, dh
    clc
    nop
    sar ch, 1
    cmpxchg cx, si
    nop
    call save1
    dec byte [PASS]
    jnz C90
; case 91
    mov word [CUR], T + 5824
    mov byte [PASS], 2
C91:
    call setup
    nop
    jmp short $+2
    times 2 nop
    bswap edi
    nop
    jmp short $+2
    times 2 nop
    mov di, [0x47ae]
    nop
    jmp short $+2
    times 2 nop
    sub dl, ch
    nop
    jmp short $+2
    times 2 nop
    imul dx
    nop
    jmp short $+2
    times 2 nop
    shld ax, ax, 1
    nop
    jmp short $+2
    times 2 nop
    shr eax, cl
    nop
    jmp short $+2
    times 2 nop
    mov ah, [0x80d8]
    nop
    jmp short $+2
    times 2 nop
    daa
    nop
    jmp short $+2
    times 2 nop
    xchg eax, ebp
    nop
    jmp short $+2
    times 2 nop
    sar eax, 2
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    bswap edi
    mov di, [0x47ae]
    sub dl, ch
    imul dx
    shld ax, ax, 1
    shr eax, cl
    mov ah, [0x80d8]
    daa
    xchg eax, ebp
    sar eax, 2
    call save1
    align 16, nop
    times 13 nop
    call setup
    bswap edi
    nop
    mov di, [0x47ae]
    sub dl, ch
    nop
    imul dx
    shld ax, ax, 1
    nop
    shr eax, cl
    mov ah, [0x80d8]
    nop
    daa
    xchg eax, ebp
    nop
    sar eax, 2
    call save1
    align 16, nop
    times 13 nop
    call setup
    bswap edi
    mov di, [0x47ae]
    nop
    sub dl, ch
    imul dx
    nop
    shld ax, ax, 1
    shr eax, cl
    nop
    mov ah, [0x80d8]
    daa
    nop
    xchg eax, ebp
    sar eax, 2
    nop
    call save1
    dec byte [PASS]
    jnz C91
; case 92
    mov word [CUR], T + 5888
    mov byte [PASS], 2
C92:
    call setup
    nop
    jmp short $+2
    times 2 nop
    jc short $+3
    inc dx
    nop
    jmp short $+2
    times 2 nop
    not dh
    nop
    jmp short $+2
    times 2 nop
    xchg dl, ah
    nop
    jmp short $+2
    times 2 nop
    sbb edx, edx
    nop
    jmp short $+2
    times 2 nop
    shr al, cl
    nop
    jmp short $+2
    times 2 nop
    imul al
    nop
    jmp short $+2
    times 2 nop
    movzx esi, al
    nop
    jmp short $+2
    times 2 nop
    shr dl, cl
    nop
    jmp short $+2
    times 2 nop
    mov dx, cx
    nop
    jmp short $+2
    times 2 nop
    xadd esi, ebx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    jc short $+3
    inc dx
    not dh
    xchg dl, ah
    sbb edx, edx
    shr al, cl
    imul al
    movzx esi, al
    shr dl, cl
    mov dx, cx
    xadd esi, ebx
    call save1
    align 16, nop
    times 13 nop
    call setup
    jc short $+3
    inc dx
    nop
    not dh
    xchg dl, ah
    nop
    sbb edx, edx
    shr al, cl
    nop
    imul al
    movzx esi, al
    nop
    shr dl, cl
    mov dx, cx
    nop
    xadd esi, ebx
    call save1
    align 16, nop
    times 13 nop
    call setup
    jc short $+3
    inc dx
    not dh
    nop
    xchg dl, ah
    sbb edx, edx
    nop
    shr al, cl
    imul al
    nop
    movzx esi, al
    shr dl, cl
    nop
    mov dx, cx
    xadd esi, ebx
    nop
    call save1
    dec byte [PASS]
    jnz C92
; case 93
    mov word [CUR], T + 5952
    mov byte [PASS], 2
C93:
    call setup
    nop
    jmp short $+2
    times 2 nop
    shl byte [0xbf14], cl
    nop
    jmp short $+2
    times 2 nop
    add ah, 0x7f
    nop
    jmp short $+2
    times 2 nop
    xchg ax, si
    nop
    jmp short $+2
    times 2 nop
    setbe dl
    nop
    jmp short $+2
    times 2 nop
    neg dl
    nop
    jmp short $+2
    times 2 nop
    cmpxchg dx, si
    nop
    jmp short $+2
    times 2 nop
    daa
    nop
    jmp short $+2
    times 2 nop
    not edx
    nop
    jmp short $+2
    times 2 nop
    mov ax, dx
    nop
    jmp short $+2
    times 2 nop
    movzx edx, word [bp+si]
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    shl byte [0xbf14], cl
    add ah, 0x7f
    xchg ax, si
    setbe dl
    neg dl
    cmpxchg dx, si
    daa
    not edx
    mov ax, dx
    movzx edx, word [bp+si]
    call save1
    align 16, nop
    times 13 nop
    call setup
    shl byte [0xbf14], cl
    nop
    add ah, 0x7f
    xchg ax, si
    nop
    setbe dl
    neg dl
    nop
    cmpxchg dx, si
    daa
    nop
    not edx
    mov ax, dx
    nop
    movzx edx, word [bp+si]
    call save1
    align 16, nop
    times 13 nop
    call setup
    shl byte [0xbf14], cl
    add ah, 0x7f
    nop
    xchg ax, si
    setbe dl
    nop
    neg dl
    cmpxchg dx, si
    nop
    daa
    not edx
    nop
    mov ax, dx
    movzx edx, word [bp+si]
    nop
    call save1
    dec byte [PASS]
    jnz C93
; case 94
    mov word [CUR], T + 6016
    mov byte [PASS], 2
C94:
    call setup
    nop
    jmp short $+2
    times 2 nop
    cwde
    nop
    jmp short $+2
    times 2 nop
    btc ax, dx
    nop
    jmp short $+2
    times 2 nop
    bts bp, ax
    nop
    jmp short $+2
    times 2 nop
    sub word [bp+di], 0x10
    nop
    jmp short $+2
    times 2 nop
    or dh, ch
    nop
    jmp short $+2
    times 2 nop
    and edi, edx
    nop
    jmp short $+2
    times 2 nop
    xadd ch, al
    nop
    jmp short $+2
    times 2 nop
    aas
    nop
    jmp short $+2
    times 2 nop
    movsx cx, ah
    nop
    jmp short $+2
    times 2 nop
    adc cl, 0xf1
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    cwde
    btc ax, dx
    bts bp, ax
    sub word [bp+di], 0x10
    or dh, ch
    and edi, edx
    xadd ch, al
    aas
    movsx cx, ah
    adc cl, 0xf1
    call save1
    align 16, nop
    times 13 nop
    call setup
    cwde
    nop
    btc ax, dx
    bts bp, ax
    nop
    sub word [bp+di], 0x10
    or dh, ch
    nop
    and edi, edx
    xadd ch, al
    nop
    aas
    movsx cx, ah
    nop
    adc cl, 0xf1
    call save1
    align 16, nop
    times 13 nop
    call setup
    cwde
    btc ax, dx
    nop
    bts bp, ax
    sub word [bp+di], 0x10
    nop
    or dh, ch
    and edi, edx
    nop
    xadd ch, al
    aas
    nop
    movsx cx, ah
    adc cl, 0xf1
    nop
    call save1
    dec byte [PASS]
    jnz C94
; case 95
    mov word [CUR], T + 6080
    mov byte [PASS], 2
C95:
    call setup
    nop
    jmp short $+2
    times 2 nop
    not dx
    nop
    jmp short $+2
    times 2 nop
    shr bx, 23
    nop
    jmp short $+2
    times 2 nop
    mov bl, al
    nop
    jmp short $+2
    times 2 nop
    xlatb
    nop
    jmp short $+2
    times 2 nop
    imul eax
    nop
    jmp short $+2
    times 2 nop
    movsx esi, al
    nop
    jmp short $+2
    times 2 nop
    bsf eax, esi
    nop
    jmp short $+2
    times 2 nop
    adc ah, 0x1
    nop
    jmp short $+2
    times 2 nop
    movsx ecx, ah
    nop
    jmp short $+2
    times 2 nop
    mov [0xd1e5], eax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    not dx
    shr bx, 23
    mov bl, al
    xlatb
    imul eax
    movsx esi, al
    bsf eax, esi
    adc ah, 0x1
    movsx ecx, ah
    mov [0xd1e5], eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    not dx
    nop
    shr bx, 23
    mov bl, al
    nop
    xlatb
    imul eax
    nop
    movsx esi, al
    bsf eax, esi
    nop
    adc ah, 0x1
    movsx ecx, ah
    nop
    mov [0xd1e5], eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    not dx
    shr bx, 23
    nop
    mov bl, al
    xlatb
    nop
    imul eax
    movsx esi, al
    nop
    bsf eax, esi
    adc ah, 0x1
    nop
    movsx ecx, ah
    mov [0xd1e5], eax
    nop
    call save1
    dec byte [PASS]
    jnz C95
; case 96
    mov word [CUR], T + 6144
    mov byte [PASS], 2
C96:
    call setup
    nop
    jmp short $+2
    times 2 nop
    bsr eax, edi
    nop
    jmp short $+2
    times 2 nop
    imul ax, ax
    nop
    jmp short $+2
    times 2 nop
    rcl al, cl
    nop
    jmp short $+2
    times 2 nop
    bsr ebx, eax
    nop
    jmp short $+2
    times 2 nop
    sbb bl, bl
    nop
    jmp short $+2
    times 2 nop
    rcl bl, cl
    nop
    jmp short $+2
    times 2 nop
    setl bh
    nop
    jmp short $+2
    times 2 nop
    push bx
    nop
    jmp short $+2
    times 2 nop
    aas
    nop
    jmp short $+2
    times 2 nop
    mov cl, 0x2e
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    bsr eax, edi
    imul ax, ax
    rcl al, cl
    bsr ebx, eax
    sbb bl, bl
    rcl bl, cl
    setl bh
    push bx
    aas
    mov cl, 0x2e
    call save1
    align 16, nop
    times 13 nop
    call setup
    bsr eax, edi
    nop
    imul ax, ax
    rcl al, cl
    nop
    bsr ebx, eax
    sbb bl, bl
    nop
    rcl bl, cl
    setl bh
    nop
    push bx
    aas
    nop
    mov cl, 0x2e
    call save1
    align 16, nop
    times 13 nop
    call setup
    bsr eax, edi
    imul ax, ax
    nop
    rcl al, cl
    bsr ebx, eax
    nop
    sbb bl, bl
    rcl bl, cl
    nop
    setl bh
    push bx
    nop
    aas
    mov cl, 0x2e
    nop
    call save1
    dec byte [PASS]
    jnz C96
; case 97
    mov word [CUR], T + 6208
    mov byte [PASS], 2
C97:
    call setup
    nop
    jmp short $+2
    times 2 nop
    not esi
    nop
    jmp short $+2
    times 2 nop
    adc dword [si], 0x50
    nop
    jmp short $+2
    times 2 nop
    and ah, [bp]
    nop
    jmp short $+2
    times 2 nop
    sub ch, [si+14]
    nop
    jmp short $+2
    times 2 nop
    push cx
    nop
    jmp short $+2
    times 2 nop
    imul cl
    nop
    jmp short $+2
    times 2 nop
    mov al, [si-72]
    nop
    jmp short $+2
    times 2 nop
    rol eax, cl
    nop
    jmp short $+2
    times 2 nop
    mov ax, cx
    nop
    jmp short $+2
    times 2 nop
    mov bh, [di]
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    not esi
    adc dword [si], 0x50
    and ah, [bp]
    sub ch, [si+14]
    push cx
    imul cl
    mov al, [si-72]
    rol eax, cl
    mov ax, cx
    mov bh, [di]
    call save1
    align 16, nop
    times 13 nop
    call setup
    not esi
    nop
    adc dword [si], 0x50
    and ah, [bp]
    nop
    sub ch, [si+14]
    push cx
    nop
    imul cl
    mov al, [si-72]
    nop
    rol eax, cl
    mov ax, cx
    nop
    mov bh, [di]
    call save1
    align 16, nop
    times 13 nop
    call setup
    not esi
    adc dword [si], 0x50
    nop
    and ah, [bp]
    sub ch, [si+14]
    nop
    push cx
    imul cl
    nop
    mov al, [si-72]
    rol eax, cl
    nop
    mov ax, cx
    mov bh, [di]
    nop
    call save1
    dec byte [PASS]
    jnz C97
; case 98
    mov word [CUR], T + 6272
    mov byte [PASS], 2
C98:
    call setup
    nop
    jmp short $+2
    times 2 nop
    stosd
    nop
    jmp short $+2
    times 2 nop
    mov dx, [bp+di]
    nop
    jmp short $+2
    times 2 nop
    mul dl
    nop
    jmp short $+2
    times 2 nop
    mov eax, edi
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    mul al
    nop
    jmp short $+2
    times 2 nop
    mov [0x9b7], ah
    nop
    jmp short $+2
    times 2 nop
    movzx ax, byte [bx]
    nop
    jmp short $+2
    times 2 nop
    sbb ax, ax
    nop
    jmp short $+2
    times 2 nop
    neg ah
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    stosd
    mov dx, [bp+di]
    mul dl
    mov eax, edi
    lodsd
    mul al
    mov [0x9b7], ah
    movzx ax, byte [bx]
    sbb ax, ax
    neg ah
    call save1
    align 16, nop
    times 13 nop
    call setup
    stosd
    nop
    mov dx, [bp+di]
    mul dl
    nop
    mov eax, edi
    lodsd
    nop
    mul al
    mov [0x9b7], ah
    nop
    movzx ax, byte [bx]
    sbb ax, ax
    nop
    neg ah
    call save1
    align 16, nop
    times 13 nop
    call setup
    stosd
    mov dx, [bp+di]
    nop
    mul dl
    mov eax, edi
    nop
    lodsd
    mul al
    nop
    mov [0x9b7], ah
    movzx ax, byte [bx]
    nop
    sbb ax, ax
    neg ah
    nop
    call save1
    dec byte [PASS]
    jnz C98
; case 99
    mov word [CUR], T + 6336
    mov byte [PASS], 2
C99:
    call setup
    nop
    jmp short $+2
    times 2 nop
    sbb [0xce19], di
    nop
    jmp short $+2
    times 2 nop
    and dword [0x8534], 0x14
    nop
    jmp short $+2
    times 2 nop
    movsx ebx, dx
    nop
    jmp short $+2
    times 2 nop
    mul si
    nop
    jmp short $+2
    times 2 nop
    mul dl
    nop
    jmp short $+2
    times 2 nop
    mov ah, [0xc2b9]
    nop
    jmp short $+2
    times 2 nop
    rcr ax, cl
    nop
    jmp short $+2
    times 2 nop
    xchg eax, ebx
    nop
    jmp short $+2
    times 2 nop
    sbb ax, ax
    nop
    jmp short $+2
    times 2 nop
    xor edx, 0x1
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    sbb [0xce19], di
    and dword [0x8534], 0x14
    movsx ebx, dx
    mul si
    mul dl
    mov ah, [0xc2b9]
    rcr ax, cl
    xchg eax, ebx
    sbb ax, ax
    xor edx, 0x1
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb [0xce19], di
    nop
    and dword [0x8534], 0x14
    movsx ebx, dx
    nop
    mul si
    mul dl
    nop
    mov ah, [0xc2b9]
    rcr ax, cl
    nop
    xchg eax, ebx
    sbb ax, ax
    nop
    xor edx, 0x1
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb [0xce19], di
    and dword [0x8534], 0x14
    nop
    movsx ebx, dx
    mul si
    nop
    mul dl
    mov ah, [0xc2b9]
    nop
    rcr ax, cl
    xchg eax, ebx
    nop
    sbb ax, ax
    xor edx, 0x1
    nop
    call save1
    dec byte [PASS]
    jnz C99
; case 100
    mov word [CUR], T + 6400
    mov byte [PASS], 2
C100:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xadd si, ax
    nop
    jmp short $+2
    times 2 nop
    ror ax, 2
    nop
    jmp short $+2
    times 2 nop
    mov di, di
    nop
    jmp short $+2
    times 2 nop
    push di
    nop
    jmp short $+2
    times 2 nop
    cmpxchg bl, bh
    nop
    jmp short $+2
    times 2 nop
    dec eax
    nop
    jmp short $+2
    times 2 nop
    bt eax, eax
    nop
    jmp short $+2
    times 2 nop
    shrd edx, edx, 24
    nop
    jmp short $+2
    times 2 nop
    lahf
    nop
    jmp short $+2
    times 2 nop
    cmpxchg al, bh
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xadd si, ax
    ror ax, 2
    mov di, di
    push di
    cmpxchg bl, bh
    dec eax
    bt eax, eax
    shrd edx, edx, 24
    lahf
    cmpxchg al, bh
    call save1
    align 16, nop
    times 13 nop
    call setup
    xadd si, ax
    nop
    ror ax, 2
    mov di, di
    nop
    push di
    cmpxchg bl, bh
    nop
    dec eax
    bt eax, eax
    nop
    shrd edx, edx, 24
    lahf
    nop
    cmpxchg al, bh
    call save1
    align 16, nop
    times 13 nop
    call setup
    xadd si, ax
    ror ax, 2
    nop
    mov di, di
    push di
    nop
    cmpxchg bl, bh
    dec eax
    nop
    bt eax, eax
    shrd edx, edx, 24
    nop
    lahf
    cmpxchg al, bh
    nop
    call save1
    dec byte [PASS]
    jnz C100
; case 101
    mov word [CUR], T + 6464
    mov byte [PASS], 2
C101:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov [di], al
    nop
    jmp short $+2
    times 2 nop
    or al, 0xda
    nop
    jmp short $+2
    times 2 nop
    xchg al, [0xc1d3]
    nop
    jmp short $+2
    times 2 nop
    xor ah, al
    nop
    jmp short $+2
    times 2 nop
    mov ax, [0xe95c]
    nop
    jmp short $+2
    times 2 nop
    dec di
    nop
    jmp short $+2
    times 2 nop
    mov al, bh
    nop
    jmp short $+2
    times 2 nop
    xchg si, bx
    nop
    jmp short $+2
    times 2 nop
    shl dx, cl
    nop
    jmp short $+2
    times 2 nop
    sbb dl, cl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov [di], al
    or al, 0xda
    xchg al, [0xc1d3]
    xor ah, al
    mov ax, [0xe95c]
    dec di
    mov al, bh
    xchg si, bx
    shl dx, cl
    sbb dl, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [di], al
    nop
    or al, 0xda
    xchg al, [0xc1d3]
    nop
    xor ah, al
    mov ax, [0xe95c]
    nop
    dec di
    mov al, bh
    nop
    xchg si, bx
    shl dx, cl
    nop
    sbb dl, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [di], al
    or al, 0xda
    nop
    xchg al, [0xc1d3]
    xor ah, al
    nop
    mov ax, [0xe95c]
    dec di
    nop
    mov al, bh
    xchg si, bx
    nop
    shl dx, cl
    sbb dl, cl
    nop
    call save1
    dec byte [PASS]
    jnz C101
; case 102
    mov word [CUR], T + 6528
    mov byte [PASS], 2
C102:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov [0x1eb4], edi
    nop
    jmp short $+2
    times 2 nop
    mov cl, dh
    nop
    jmp short $+2
    times 2 nop
    mov cl, al
    nop
    jmp short $+2
    times 2 nop
    mov ch, 0x29
    nop
    jmp short $+2
    times 2 nop
    clc
    nop
    jmp short $+2
    times 2 nop
    xchg ecx, ebx
    nop
    jmp short $+2
    times 2 nop
    setz ch
    nop
    jmp short $+2
    times 2 nop
    cwde
    nop
    jmp short $+2
    times 2 nop
    mov al, [0xb03e]
    nop
    jmp short $+2
    times 2 nop
    xadd ebp, ebp
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov [0x1eb4], edi
    mov cl, dh
    mov cl, al
    mov ch, 0x29
    clc
    xchg ecx, ebx
    setz ch
    cwde
    mov al, [0xb03e]
    xadd ebp, ebp
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [0x1eb4], edi
    nop
    mov cl, dh
    mov cl, al
    nop
    mov ch, 0x29
    clc
    nop
    xchg ecx, ebx
    setz ch
    nop
    cwde
    mov al, [0xb03e]
    nop
    xadd ebp, ebp
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [0x1eb4], edi
    mov cl, dh
    nop
    mov cl, al
    mov ch, 0x29
    nop
    clc
    xchg ecx, ebx
    nop
    setz ch
    cwde
    nop
    mov al, [0xb03e]
    xadd ebp, ebp
    nop
    call save1
    dec byte [PASS]
    jnz C102
; case 103
    mov word [CUR], T + 6592
    mov byte [PASS], 2
C103:
    call setup
    nop
    jmp short $+2
    times 2 nop
    rol dword [0xd57d], 5
    nop
    jmp short $+2
    times 2 nop
    xchg bl, dh
    nop
    jmp short $+2
    times 2 nop
    and bh, 0x1
    nop
    jmp short $+2
    times 2 nop
    mov [bx+si], cl
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    sbb ax, ax
    nop
    jmp short $+2
    times 2 nop
    sar ah, 1
    nop
    jmp short $+2
    times 2 nop
    sbb al, al
    nop
    jmp short $+2
    times 2 nop
    ror ax, cl
    nop
    jmp short $+2
    times 2 nop
    mov ax, 0x815a
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    rol dword [0xd57d], 5
    xchg bl, dh
    and bh, 0x1
    mov [bx+si], cl
    lodsd
    sbb ax, ax
    sar ah, 1
    sbb al, al
    ror ax, cl
    mov ax, 0x815a
    call save1
    align 16, nop
    times 13 nop
    call setup
    rol dword [0xd57d], 5
    nop
    xchg bl, dh
    and bh, 0x1
    nop
    mov [bx+si], cl
    lodsd
    nop
    sbb ax, ax
    sar ah, 1
    nop
    sbb al, al
    ror ax, cl
    nop
    mov ax, 0x815a
    call save1
    align 16, nop
    times 13 nop
    call setup
    rol dword [0xd57d], 5
    xchg bl, dh
    nop
    and bh, 0x1
    mov [bx+si], cl
    nop
    lodsd
    sbb ax, ax
    nop
    sar ah, 1
    sbb al, al
    nop
    ror ax, cl
    mov ax, 0x815a
    nop
    call save1
    dec byte [PASS]
    jnz C103
; case 104
    mov word [CUR], T + 6656
    mov byte [PASS], 2
C104:
    call setup
    nop
    jmp short $+2
    times 2 nop
    lahf
    nop
    jmp short $+2
    times 2 nop
    xadd ax, ax
    nop
    jmp short $+2
    times 2 nop
    mov [0x53dc], ax
    nop
    jmp short $+2
    times 2 nop
    xchg eax, ebx
    nop
    jmp short $+2
    times 2 nop
    mov ecx, [bp]
    nop
    jmp short $+2
    times 2 nop
    adc ah, cl
    nop
    jmp short $+2
    times 2 nop
    stosb
    nop
    jmp short $+2
    times 2 nop
    rcr edi, 3
    nop
    jmp short $+2
    times 2 nop
    cmp cx, [bp]
    nop
    jmp short $+2
    times 2 nop
    shr ebp, cl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    lahf
    xadd ax, ax
    mov [0x53dc], ax
    xchg eax, ebx
    mov ecx, [bp]
    adc ah, cl
    stosb
    rcr edi, 3
    cmp cx, [bp]
    shr ebp, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    lahf
    nop
    xadd ax, ax
    mov [0x53dc], ax
    nop
    xchg eax, ebx
    mov ecx, [bp]
    nop
    adc ah, cl
    stosb
    nop
    rcr edi, 3
    cmp cx, [bp]
    nop
    shr ebp, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    lahf
    xadd ax, ax
    nop
    mov [0x53dc], ax
    xchg eax, ebx
    nop
    mov ecx, [bp]
    adc ah, cl
    nop
    stosb
    rcr edi, 3
    nop
    cmp cx, [bp]
    shr ebp, cl
    nop
    call save1
    dec byte [PASS]
    jnz C104
; case 105
    mov word [CUR], T + 6720
    mov byte [PASS], 2
C105:
    call setup
    nop
    jmp short $+2
    times 2 nop
    adc ecx, ecx
    nop
    jmp short $+2
    times 2 nop
    mov esi, eax
    nop
    jmp short $+2
    times 2 nop
    sbb bl, [si]
    nop
    jmp short $+2
    times 2 nop
    sbb ebx, ebx
    nop
    jmp short $+2
    times 2 nop
    adc bh, bl
    nop
    jmp short $+2
    times 2 nop
    bsf ebx, ebx
    nop
    jmp short $+2
    times 2 nop
    mov bx, 0x4f6
    nop
    jmp short $+2
    times 2 nop
    salc
    nop
    jmp short $+2
    times 2 nop
    xchg al, ah
    nop
    jmp short $+2
    times 2 nop
    mov al, 0xf4
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    adc ecx, ecx
    mov esi, eax
    sbb bl, [si]
    sbb ebx, ebx
    adc bh, bl
    bsf ebx, ebx
    mov bx, 0x4f6
    salc
    xchg al, ah
    mov al, 0xf4
    call save1
    align 16, nop
    times 13 nop
    call setup
    adc ecx, ecx
    nop
    mov esi, eax
    sbb bl, [si]
    nop
    sbb ebx, ebx
    adc bh, bl
    nop
    bsf ebx, ebx
    mov bx, 0x4f6
    nop
    salc
    xchg al, ah
    nop
    mov al, 0xf4
    call save1
    align 16, nop
    times 13 nop
    call setup
    adc ecx, ecx
    mov esi, eax
    nop
    sbb bl, [si]
    sbb ebx, ebx
    nop
    adc bh, bl
    bsf ebx, ebx
    nop
    mov bx, 0x4f6
    salc
    nop
    xchg al, ah
    mov al, 0xf4
    nop
    call save1
    dec byte [PASS]
    jnz C105
; case 106
    mov word [CUR], T + 6784
    mov byte [PASS], 2
C106:
    call setup
    nop
    jmp short $+2
    times 2 nop
    shrd si, bp, 14
    nop
    jmp short $+2
    times 2 nop
    movzx edi, byte [0xe2ec]
    nop
    jmp short $+2
    times 2 nop
    xor [bp+di], si
    nop
    jmp short $+2
    times 2 nop
    mov [bx+di], cx
    nop
    jmp short $+2
    times 2 nop
    lodsb
    nop
    jmp short $+2
    times 2 nop
    cmp ax, 0x12
    nop
    jmp short $+2
    times 2 nop
    xadd eax, eax
    nop
    jmp short $+2
    times 2 nop
    neg al
    nop
    jmp short $+2
    times 2 nop
    movzx ebx, ah
    nop
    jmp short $+2
    times 2 nop
    dec bh
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    shrd si, bp, 14
    movzx edi, byte [0xe2ec]
    xor [bp+di], si
    mov [bx+di], cx
    lodsb
    cmp ax, 0x12
    xadd eax, eax
    neg al
    movzx ebx, ah
    dec bh
    call save1
    align 16, nop
    times 13 nop
    call setup
    shrd si, bp, 14
    nop
    movzx edi, byte [0xe2ec]
    xor [bp+di], si
    nop
    mov [bx+di], cx
    lodsb
    nop
    cmp ax, 0x12
    xadd eax, eax
    nop
    neg al
    movzx ebx, ah
    nop
    dec bh
    call save1
    align 16, nop
    times 13 nop
    call setup
    shrd si, bp, 14
    movzx edi, byte [0xe2ec]
    nop
    xor [bp+di], si
    mov [bx+di], cx
    nop
    lodsb
    cmp ax, 0x12
    nop
    xadd eax, eax
    neg al
    nop
    movzx ebx, ah
    dec bh
    nop
    call save1
    dec byte [PASS]
    jnz C106
; case 107
    mov word [CUR], T + 6848
    mov byte [PASS], 2
C107:
    call setup
    nop
    jmp short $+2
    times 2 nop
    sbb ecx, ecx
    nop
    jmp short $+2
    times 2 nop
    push cx
    nop
    jmp short $+2
    times 2 nop
    xchg cl, bl
    nop
    jmp short $+2
    times 2 nop
    xadd ebp, ecx
    nop
    jmp short $+2
    times 2 nop
    pop bp
    nop
    jmp short $+2
    times 2 nop
    mul bl
    nop
    jmp short $+2
    times 2 nop
    jc short $+3
    inc cx
    nop
    jmp short $+2
    times 2 nop
    mov ecx, [bp+di]
    nop
    jmp short $+2
    times 2 nop
    sub ecx, ecx
    nop
    jmp short $+2
    times 2 nop
    cmp ecx, ecx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    sbb ecx, ecx
    push cx
    xchg cl, bl
    xadd ebp, ecx
    pop bp
    mul bl
    jc short $+3
    inc cx
    mov ecx, [bp+di]
    sub ecx, ecx
    cmp ecx, ecx
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb ecx, ecx
    nop
    push cx
    xchg cl, bl
    nop
    xadd ebp, ecx
    pop bp
    nop
    mul bl
    jc short $+3
    inc cx
    nop
    mov ecx, [bp+di]
    sub ecx, ecx
    nop
    cmp ecx, ecx
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb ecx, ecx
    push cx
    nop
    xchg cl, bl
    xadd ebp, ecx
    nop
    pop bp
    mul bl
    nop
    jc short $+3
    inc cx
    mov ecx, [bp+di]
    nop
    sub ecx, ecx
    cmp ecx, ecx
    nop
    call save1
    dec byte [PASS]
    jnz C107
; case 108
    mov word [CUR], T + 6912
    mov byte [PASS], 2
C108:
    call setup
    nop
    jmp short $+2
    times 2 nop
    pop ax
    nop
    jmp short $+2
    times 2 nop
    sbb edx, 0x1
    nop
    jmp short $+2
    times 2 nop
    sbb dx, dx
    nop
    jmp short $+2
    times 2 nop
    mov dh, [0xe254]
    nop
    jmp short $+2
    times 2 nop
    mov dh, [0xe7b6]
    nop
    jmp short $+2
    times 2 nop
    sahf
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    xchg al, [0xc7b4]
    nop
    jmp short $+2
    times 2 nop
    xchg ax, si
    nop
    jmp short $+2
    times 2 nop
    mov cl, [0xed7d]
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    pop ax
    sbb edx, 0x1
    sbb dx, dx
    mov dh, [0xe254]
    mov dh, [0xe7b6]
    sahf
    lodsd
    xchg al, [0xc7b4]
    xchg ax, si
    mov cl, [0xed7d]
    call save1
    align 16, nop
    times 13 nop
    call setup
    pop ax
    nop
    sbb edx, 0x1
    sbb dx, dx
    nop
    mov dh, [0xe254]
    mov dh, [0xe7b6]
    nop
    sahf
    lodsd
    nop
    xchg al, [0xc7b4]
    xchg ax, si
    nop
    mov cl, [0xed7d]
    call save1
    align 16, nop
    times 13 nop
    call setup
    pop ax
    sbb edx, 0x1
    nop
    sbb dx, dx
    mov dh, [0xe254]
    nop
    mov dh, [0xe7b6]
    sahf
    nop
    lodsd
    xchg al, [0xc7b4]
    nop
    xchg ax, si
    mov cl, [0xed7d]
    nop
    call save1
    dec byte [PASS]
    jnz C108
; case 109
    mov word [CUR], T + 6976
    mov byte [PASS], 2
C109:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xadd bh, dh
    nop
    jmp short $+2
    times 2 nop
    add edx, 0x7f
    nop
    jmp short $+2
    times 2 nop
    xadd al, bl
    nop
    jmp short $+2
    times 2 nop
    mov al, bh
    nop
    jmp short $+2
    times 2 nop
    shld bx, bp, 10
    nop
    jmp short $+2
    times 2 nop
    mov byte [bx+di+0x4a1b], 0xbd
    nop
    jmp short $+2
    times 2 nop
    mov ch, [bx+di+0x79fd]
    nop
    jmp short $+2
    times 2 nop
    sbb bh, bh
    nop
    jmp short $+2
    times 2 nop
    cmp ecx, ecx
    nop
    jmp short $+2
    times 2 nop
    mov ebx, 0x1ee2d7c3
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xadd bh, dh
    add edx, 0x7f
    xadd al, bl
    mov al, bh
    shld bx, bp, 10
    mov byte [bx+di+0x4a1b], 0xbd
    mov ch, [bx+di+0x79fd]
    sbb bh, bh
    cmp ecx, ecx
    mov ebx, 0x1ee2d7c3
    call save1
    align 16, nop
    times 13 nop
    call setup
    xadd bh, dh
    nop
    add edx, 0x7f
    xadd al, bl
    nop
    mov al, bh
    shld bx, bp, 10
    nop
    mov byte [bx+di+0x4a1b], 0xbd
    mov ch, [bx+di+0x79fd]
    nop
    sbb bh, bh
    cmp ecx, ecx
    nop
    mov ebx, 0x1ee2d7c3
    call save1
    align 16, nop
    times 13 nop
    call setup
    xadd bh, dh
    add edx, 0x7f
    nop
    xadd al, bl
    mov al, bh
    nop
    shld bx, bp, 10
    mov byte [bx+di+0x4a1b], 0xbd
    nop
    mov ch, [bx+di+0x79fd]
    sbb bh, bh
    nop
    cmp ecx, ecx
    mov ebx, 0x1ee2d7c3
    nop
    call save1
    dec byte [PASS]
    jnz C109
; case 110
    mov word [CUR], T + 7040
    mov byte [PASS], 2
C110:
    call setup
    nop
    jmp short $+2
    times 2 nop
    movsx edi, bh
    nop
    jmp short $+2
    times 2 nop
    neg cl
    nop
    jmp short $+2
    times 2 nop
    shld ecx, ecx, 21
    nop
    jmp short $+2
    times 2 nop
    rol ebx, cl
    nop
    jmp short $+2
    times 2 nop
    neg bx
    nop
    jmp short $+2
    times 2 nop
    sub ebx, ebp
    nop
    jmp short $+2
    times 2 nop
    xadd bx, bx
    nop
    jmp short $+2
    times 2 nop
    imul bx, bx
    nop
    jmp short $+2
    times 2 nop
    and bx, [0x840]
    nop
    jmp short $+2
    times 2 nop
    mul bl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    movsx edi, bh
    neg cl
    shld ecx, ecx, 21
    rol ebx, cl
    neg bx
    sub ebx, ebp
    xadd bx, bx
    imul bx, bx
    and bx, [0x840]
    mul bl
    call save1
    align 16, nop
    times 13 nop
    call setup
    movsx edi, bh
    nop
    neg cl
    shld ecx, ecx, 21
    nop
    rol ebx, cl
    neg bx
    nop
    sub ebx, ebp
    xadd bx, bx
    nop
    imul bx, bx
    and bx, [0x840]
    nop
    mul bl
    call save1
    align 16, nop
    times 13 nop
    call setup
    movsx edi, bh
    neg cl
    nop
    shld ecx, ecx, 21
    rol ebx, cl
    nop
    neg bx
    sub ebx, ebp
    nop
    xadd bx, bx
    imul bx, bx
    nop
    and bx, [0x840]
    mul bl
    nop
    call save1
    dec byte [PASS]
    jnz C110
; case 111
    mov word [CUR], T + 7104
    mov byte [PASS], 2
C111:
    call setup
    nop
    jmp short $+2
    times 2 nop
    adc dl, cl
    nop
    jmp short $+2
    times 2 nop
    btc eax, ecx
    nop
    jmp short $+2
    times 2 nop
    mul al
    nop
    jmp short $+2
    times 2 nop
    neg ah
    nop
    jmp short $+2
    times 2 nop
    xadd cx, ax
    nop
    jmp short $+2
    times 2 nop
    movsd
    nop
    jmp short $+2
    times 2 nop
    pop si
    nop
    jmp short $+2
    times 2 nop
    dec si
    nop
    jmp short $+2
    times 2 nop
    xchg esi, edx
    nop
    jmp short $+2
    times 2 nop
    imul ecx, esi
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    adc dl, cl
    btc eax, ecx
    mul al
    neg ah
    xadd cx, ax
    movsd
    pop si
    dec si
    xchg esi, edx
    imul ecx, esi
    call save1
    align 16, nop
    times 13 nop
    call setup
    adc dl, cl
    nop
    btc eax, ecx
    mul al
    nop
    neg ah
    xadd cx, ax
    nop
    movsd
    pop si
    nop
    dec si
    xchg esi, edx
    nop
    imul ecx, esi
    call save1
    align 16, nop
    times 13 nop
    call setup
    adc dl, cl
    btc eax, ecx
    nop
    mul al
    neg ah
    nop
    xadd cx, ax
    movsd
    nop
    pop si
    dec si
    nop
    xchg esi, edx
    imul ecx, esi
    nop
    call save1
    dec byte [PASS]
    jnz C111
; case 112
    mov word [CUR], T + 7168
    mov byte [PASS], 2
C112:
    call setup
    nop
    jmp short $+2
    times 2 nop
    sar dh, 3
    nop
    jmp short $+2
    times 2 nop
    sar ah, cl
    nop
    jmp short $+2
    times 2 nop
    and dx, dx
    nop
    jmp short $+2
    times 2 nop
    imul edx
    nop
    jmp short $+2
    times 2 nop
    mov [bp+si], ax
    nop
    jmp short $+2
    times 2 nop
    neg ax
    nop
    jmp short $+2
    times 2 nop
    imul ecx
    nop
    jmp short $+2
    times 2 nop
    xor al, ah
    nop
    jmp short $+2
    times 2 nop
    rcr ax, cl
    nop
    jmp short $+2
    times 2 nop
    inc al
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    sar dh, 3
    sar ah, cl
    and dx, dx
    imul edx
    mov [bp+si], ax
    neg ax
    imul ecx
    xor al, ah
    rcr ax, cl
    inc al
    call save1
    align 16, nop
    times 13 nop
    call setup
    sar dh, 3
    nop
    sar ah, cl
    and dx, dx
    nop
    imul edx
    mov [bp+si], ax
    nop
    neg ax
    imul ecx
    nop
    xor al, ah
    rcr ax, cl
    nop
    inc al
    call save1
    align 16, nop
    times 13 nop
    call setup
    sar dh, 3
    sar ah, cl
    nop
    and dx, dx
    imul edx
    nop
    mov [bp+si], ax
    neg ax
    nop
    imul ecx
    xor al, ah
    nop
    rcr ax, cl
    inc al
    nop
    call save1
    dec byte [PASS]
    jnz C112
; case 113
    mov word [CUR], T + 7232
    mov byte [PASS], 2
C113:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov ah, 0x2
    nop
    jmp short $+2
    times 2 nop
    pop dx
    nop
    jmp short $+2
    times 2 nop
    bsr eax, edx
    nop
    jmp short $+2
    times 2 nop
    setc ah
    nop
    jmp short $+2
    times 2 nop
    mul ecx
    nop
    jmp short $+2
    times 2 nop
    bsr ebp, eax
    nop
    jmp short $+2
    times 2 nop
    cmpxchg ah, ah
    nop
    jmp short $+2
    times 2 nop
    salc
    nop
    jmp short $+2
    times 2 nop
    xchg eax, ebp
    nop
    jmp short $+2
    times 2 nop
    movsb
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov ah, 0x2
    pop dx
    bsr eax, edx
    setc ah
    mul ecx
    bsr ebp, eax
    cmpxchg ah, ah
    salc
    xchg eax, ebp
    movsb
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov ah, 0x2
    nop
    pop dx
    bsr eax, edx
    nop
    setc ah
    mul ecx
    nop
    bsr ebp, eax
    cmpxchg ah, ah
    nop
    salc
    xchg eax, ebp
    nop
    movsb
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov ah, 0x2
    pop dx
    nop
    bsr eax, edx
    setc ah
    nop
    mul ecx
    bsr ebp, eax
    nop
    cmpxchg ah, ah
    salc
    nop
    xchg eax, ebp
    movsb
    nop
    call save1
    dec byte [PASS]
    jnz C113
; case 114
    mov word [CUR], T + 7296
    mov byte [PASS], 2
C114:
    call setup
    nop
    jmp short $+2
    times 2 nop
    ror esi, 21
    nop
    jmp short $+2
    times 2 nop
    mov esi, [bx]
    nop
    jmp short $+2
    times 2 nop
    inc edx
    nop
    jmp short $+2
    times 2 nop
    sbb bl, [0xe799]
    nop
    jmp short $+2
    times 2 nop
    not bx
    nop
    jmp short $+2
    times 2 nop
    js short $+3
    inc bp
    nop
    jmp short $+2
    times 2 nop
    aad
    nop
    jmp short $+2
    times 2 nop
    clc
    nop
    jmp short $+2
    times 2 nop
    mov ah, dl
    nop
    jmp short $+2
    times 2 nop
    add ah, [0xe1e5]
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    ror esi, 21
    mov esi, [bx]
    inc edx
    sbb bl, [0xe799]
    not bx
    js short $+3
    inc bp
    aad
    clc
    mov ah, dl
    add ah, [0xe1e5]
    call save1
    align 16, nop
    times 13 nop
    call setup
    ror esi, 21
    nop
    mov esi, [bx]
    inc edx
    nop
    sbb bl, [0xe799]
    not bx
    nop
    js short $+3
    inc bp
    aad
    nop
    clc
    mov ah, dl
    nop
    add ah, [0xe1e5]
    call save1
    align 16, nop
    times 13 nop
    call setup
    ror esi, 21
    mov esi, [bx]
    nop
    inc edx
    sbb bl, [0xe799]
    nop
    not bx
    js short $+3
    inc bp
    nop
    aad
    clc
    nop
    mov ah, dl
    add ah, [0xe1e5]
    nop
    call save1
    dec byte [PASS]
    jnz C114
; case 115
    mov word [CUR], T + 7360
    mov byte [PASS], 2
C115:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov dl, 0x6e
    nop
    jmp short $+2
    times 2 nop
    neg dx
    nop
    jmp short $+2
    times 2 nop
    xchg bp, bx
    nop
    jmp short $+2
    times 2 nop
    add dword [bp+di+0xfe3], 0x68
    nop
    jmp short $+2
    times 2 nop
    movzx bp, byte [bp]
    nop
    jmp short $+2
    times 2 nop
    mov al, [bp+di]
    nop
    jmp short $+2
    times 2 nop
    neg ax
    nop
    jmp short $+2
    times 2 nop
    rcl al, 3
    nop
    jmp short $+2
    times 2 nop
    movsx ebp, ax
    nop
    jmp short $+2
    times 2 nop
    stosd
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov dl, 0x6e
    neg dx
    xchg bp, bx
    add dword [bp+di+0xfe3], 0x68
    movzx bp, byte [bp]
    mov al, [bp+di]
    neg ax
    rcl al, 3
    movsx ebp, ax
    stosd
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov dl, 0x6e
    nop
    neg dx
    xchg bp, bx
    nop
    add dword [bp+di+0xfe3], 0x68
    movzx bp, byte [bp]
    nop
    mov al, [bp+di]
    neg ax
    nop
    rcl al, 3
    movsx ebp, ax
    nop
    stosd
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov dl, 0x6e
    neg dx
    nop
    xchg bp, bx
    add dword [bp+di+0xfe3], 0x68
    nop
    movzx bp, byte [bp]
    mov al, [bp+di]
    nop
    neg ax
    rcl al, 3
    nop
    movsx ebp, ax
    stosd
    nop
    call save1
    dec byte [PASS]
    jnz C115
; case 116
    mov word [CUR], T + 7424
    mov byte [PASS], 2
C116:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov di, bx
    nop
    jmp short $+2
    times 2 nop
    rcl dl, 1
    nop
    jmp short $+2
    times 2 nop
    cmp dh, 0x7f
    nop
    jmp short $+2
    times 2 nop
    rcl edx, cl
    nop
    jmp short $+2
    times 2 nop
    adc dh, [0xda89]
    nop
    jmp short $+2
    times 2 nop
    pop cx
    nop
    jmp short $+2
    times 2 nop
    shl ecx, 3
    nop
    jmp short $+2
    times 2 nop
    sbb ecx, ecx
    nop
    jmp short $+2
    times 2 nop
    movsx ebx, ch
    nop
    jmp short $+2
    times 2 nop
    mov [0x707a], bx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov di, bx
    rcl dl, 1
    cmp dh, 0x7f
    rcl edx, cl
    adc dh, [0xda89]
    pop cx
    shl ecx, 3
    sbb ecx, ecx
    movsx ebx, ch
    mov [0x707a], bx
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov di, bx
    nop
    rcl dl, 1
    cmp dh, 0x7f
    nop
    rcl edx, cl
    adc dh, [0xda89]
    nop
    pop cx
    shl ecx, 3
    nop
    sbb ecx, ecx
    movsx ebx, ch
    nop
    mov [0x707a], bx
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov di, bx
    rcl dl, 1
    nop
    cmp dh, 0x7f
    rcl edx, cl
    nop
    adc dh, [0xda89]
    pop cx
    nop
    shl ecx, 3
    sbb ecx, ecx
    nop
    movsx ebx, ch
    mov [0x707a], bx
    nop
    call save1
    dec byte [PASS]
    jnz C116
; case 117
    mov word [CUR], T + 7488
    mov byte [PASS], 2
C117:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov [0x10a1], edx
    nop
    jmp short $+2
    times 2 nop
    xadd al, ch
    nop
    jmp short $+2
    times 2 nop
    movsx eax, byte [bx+si]
    nop
    jmp short $+2
    times 2 nop
    mov ebp, 0x189a5796
    nop
    jmp short $+2
    times 2 nop
    movsx edi, bp
    nop
    jmp short $+2
    times 2 nop
    adc byte [bp+si+0x963b], 0x20
    nop
    jmp short $+2
    times 2 nop
    shl ah, cl
    nop
    jmp short $+2
    times 2 nop
    shrd di, si, 7
    nop
    jmp short $+2
    times 2 nop
    push word [bp+di]
    nop
    jmp short $+2
    times 2 nop
    aam
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov [0x10a1], edx
    xadd al, ch
    movsx eax, byte [bx+si]
    mov ebp, 0x189a5796
    movsx edi, bp
    adc byte [bp+si+0x963b], 0x20
    shl ah, cl
    shrd di, si, 7
    push word [bp+di]
    aam
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [0x10a1], edx
    nop
    xadd al, ch
    movsx eax, byte [bx+si]
    nop
    mov ebp, 0x189a5796
    movsx edi, bp
    nop
    adc byte [bp+si+0x963b], 0x20
    shl ah, cl
    nop
    shrd di, si, 7
    push word [bp+di]
    nop
    aam
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [0x10a1], edx
    xadd al, ch
    nop
    movsx eax, byte [bx+si]
    mov ebp, 0x189a5796
    nop
    movsx edi, bp
    adc byte [bp+si+0x963b], 0x20
    nop
    shl ah, cl
    shrd di, si, 7
    nop
    push word [bp+di]
    aam
    nop
    call save1
    dec byte [PASS]
    jnz C117
; case 118
    mov word [CUR], T + 7552
    mov byte [PASS], 2
C118:
    call setup
    nop
    jmp short $+2
    times 2 nop
    adc bx, [si]
    nop
    jmp short $+2
    times 2 nop
    mov bx, ax
    nop
    jmp short $+2
    times 2 nop
    and ebx, ebx
    nop
    jmp short $+2
    times 2 nop
    shr ebx, cl
    nop
    jmp short $+2
    times 2 nop
    mov dword [bx+di+0xe5e3], 0xc18d5070
    nop
    jmp short $+2
    times 2 nop
    dec bh
    nop
    jmp short $+2
    times 2 nop
    sbb bx, bx
    nop
    jmp short $+2
    times 2 nop
    cmc
    nop
    jmp short $+2
    times 2 nop
    mov bh, 0x4f
    nop
    jmp short $+2
    times 2 nop
    mov ebx, ecx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    adc bx, [si]
    mov bx, ax
    and ebx, ebx
    shr ebx, cl
    mov dword [bx+di+0xe5e3], 0xc18d5070
    dec bh
    sbb bx, bx
    cmc
    mov bh, 0x4f
    mov ebx, ecx
    call save1
    align 16, nop
    times 13 nop
    call setup
    adc bx, [si]
    nop
    mov bx, ax
    and ebx, ebx
    nop
    shr ebx, cl
    mov dword [bx+di+0xe5e3], 0xc18d5070
    nop
    dec bh
    sbb bx, bx
    nop
    cmc
    mov bh, 0x4f
    nop
    mov ebx, ecx
    call save1
    align 16, nop
    times 13 nop
    call setup
    adc bx, [si]
    mov bx, ax
    nop
    and ebx, ebx
    shr ebx, cl
    nop
    mov dword [bx+di+0xe5e3], 0xc18d5070
    dec bh
    nop
    sbb bx, bx
    cmc
    nop
    mov bh, 0x4f
    mov ebx, ecx
    nop
    call save1
    dec byte [PASS]
    jnz C118
; case 119
    mov word [CUR], T + 7616
    mov byte [PASS], 2
C119:
    call setup
    nop
    jmp short $+2
    times 2 nop
    shrd bp, bp, 11
    nop
    jmp short $+2
    times 2 nop
    add [bp+si], cl
    nop
    jmp short $+2
    times 2 nop
    movsx cx, dh
    nop
    jmp short $+2
    times 2 nop
    rcr bl, 3
    nop
    jmp short $+2
    times 2 nop
    mov bh, bh
    nop
    jmp short $+2
    times 2 nop
    mov al, bl
    nop
    jmp short $+2
    times 2 nop
    mov eax, 0xcc94a685
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    shl eax, cl
    nop
    jmp short $+2
    times 2 nop
    adc eax, eax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    shrd bp, bp, 11
    add [bp+si], cl
    movsx cx, dh
    rcr bl, 3
    mov bh, bh
    mov al, bl
    mov eax, 0xcc94a685
    lodsd
    shl eax, cl
    adc eax, eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    shrd bp, bp, 11
    nop
    add [bp+si], cl
    movsx cx, dh
    nop
    rcr bl, 3
    mov bh, bh
    nop
    mov al, bl
    mov eax, 0xcc94a685
    nop
    lodsd
    shl eax, cl
    nop
    adc eax, eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    shrd bp, bp, 11
    add [bp+si], cl
    nop
    movsx cx, dh
    rcr bl, 3
    nop
    mov bh, bh
    mov al, bl
    nop
    mov eax, 0xcc94a685
    lodsd
    nop
    shl eax, cl
    adc eax, eax
    nop
    call save1
    dec byte [PASS]
    jnz C119
; case 120
    mov word [CUR], T + 7680
    mov byte [PASS], 2
C120:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov ebp, 0x63ff58b6
    nop
    jmp short $+2
    times 2 nop
    ror dh, cl
    nop
    jmp short $+2
    times 2 nop
    sbb dl, dl
    nop
    jmp short $+2
    times 2 nop
    stc
    nop
    jmp short $+2
    times 2 nop
    xadd ch, dh
    nop
    jmp short $+2
    times 2 nop
    xadd cx, cx
    nop
    jmp short $+2
    times 2 nop
    movsb
    nop
    jmp short $+2
    times 2 nop
    mov al, [bp+si]
    nop
    jmp short $+2
    times 2 nop
    mov eax, ebx
    nop
    jmp short $+2
    times 2 nop
    mul eax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov ebp, 0x63ff58b6
    ror dh, cl
    sbb dl, dl
    stc
    xadd ch, dh
    xadd cx, cx
    movsb
    mov al, [bp+si]
    mov eax, ebx
    mul eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov ebp, 0x63ff58b6
    nop
    ror dh, cl
    sbb dl, dl
    nop
    stc
    xadd ch, dh
    nop
    xadd cx, cx
    movsb
    nop
    mov al, [bp+si]
    mov eax, ebx
    nop
    mul eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov ebp, 0x63ff58b6
    ror dh, cl
    nop
    sbb dl, dl
    stc
    nop
    xadd ch, dh
    xadd cx, cx
    nop
    movsb
    mov al, [bp+si]
    nop
    mov eax, ebx
    mul eax
    nop
    call save1
    dec byte [PASS]
    jnz C120
; case 121
    mov word [CUR], T + 7744
    mov byte [PASS], 2
C121:
    call setup
    nop
    jmp short $+2
    times 2 nop
    or bx, bp
    nop
    jmp short $+2
    times 2 nop
    bsf edi, ebx
    nop
    jmp short $+2
    times 2 nop
    mov bh, [bx+si]
    nop
    jmp short $+2
    times 2 nop
    mov di, bx
    nop
    jmp short $+2
    times 2 nop
    cmpxchg bl, al
    nop
    jmp short $+2
    times 2 nop
    movsx ebx, ax
    nop
    jmp short $+2
    times 2 nop
    ror bl, 3
    nop
    jmp short $+2
    times 2 nop
    cwd
    nop
    jmp short $+2
    times 2 nop
    add edx, 0x7f
    nop
    jmp short $+2
    times 2 nop
    mov ch, dl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    or bx, bp
    bsf edi, ebx
    mov bh, [bx+si]
    mov di, bx
    cmpxchg bl, al
    movsx ebx, ax
    ror bl, 3
    cwd
    add edx, 0x7f
    mov ch, dl
    call save1
    align 16, nop
    times 13 nop
    call setup
    or bx, bp
    nop
    bsf edi, ebx
    mov bh, [bx+si]
    nop
    mov di, bx
    cmpxchg bl, al
    nop
    movsx ebx, ax
    ror bl, 3
    nop
    cwd
    add edx, 0x7f
    nop
    mov ch, dl
    call save1
    align 16, nop
    times 13 nop
    call setup
    or bx, bp
    bsf edi, ebx
    nop
    mov bh, [bx+si]
    mov di, bx
    nop
    cmpxchg bl, al
    movsx ebx, ax
    nop
    ror bl, 3
    cwd
    nop
    add edx, 0x7f
    mov ch, dl
    nop
    call save1
    dec byte [PASS]
    jnz C121
; case 122
    mov word [CUR], T + 7808
    mov byte [PASS], 2
C122:
    call setup
    nop
    jmp short $+2
    times 2 nop
    movsd
    nop
    jmp short $+2
    times 2 nop
    mov esi, 0x9b05389e
    nop
    jmp short $+2
    times 2 nop
    mov si, [0xefb2]
    nop
    jmp short $+2
    times 2 nop
    sub si, 0x6d
    nop
    jmp short $+2
    times 2 nop
    push word [bp+si]
    nop
    jmp short $+2
    times 2 nop
    and [di+0x9df5], cx
    nop
    jmp short $+2
    times 2 nop
    mov di, [bx+si]
    nop
    jmp short $+2
    times 2 nop
    mov cx, di
    nop
    jmp short $+2
    times 2 nop
    cmpxchg edi, eax
    nop
    jmp short $+2
    times 2 nop
    mov ah, [bx]
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    movsd
    mov esi, 0x9b05389e
    mov si, [0xefb2]
    sub si, 0x6d
    push word [bp+si]
    and [di+0x9df5], cx
    mov di, [bx+si]
    mov cx, di
    cmpxchg edi, eax
    mov ah, [bx]
    call save1
    align 16, nop
    times 13 nop
    call setup
    movsd
    nop
    mov esi, 0x9b05389e
    mov si, [0xefb2]
    nop
    sub si, 0x6d
    push word [bp+si]
    nop
    and [di+0x9df5], cx
    mov di, [bx+si]
    nop
    mov cx, di
    cmpxchg edi, eax
    nop
    mov ah, [bx]
    call save1
    align 16, nop
    times 13 nop
    call setup
    movsd
    mov esi, 0x9b05389e
    nop
    mov si, [0xefb2]
    sub si, 0x6d
    nop
    push word [bp+si]
    and [di+0x9df5], cx
    nop
    mov di, [bx+si]
    mov cx, di
    nop
    cmpxchg edi, eax
    mov ah, [bx]
    nop
    call save1
    dec byte [PASS]
    jnz C122
; case 123
    mov word [CUR], T + 7872
    mov byte [PASS], 2
C123:
    call setup
    nop
    jmp short $+2
    times 2 nop
    cmpxchg dx, si
    nop
    jmp short $+2
    times 2 nop
    xlatb
    nop
    jmp short $+2
    times 2 nop
    shl ax, 2
    nop
    jmp short $+2
    times 2 nop
    mov ah, 0xe8
    nop
    jmp short $+2
    times 2 nop
    dec ah
    nop
    jmp short $+2
    times 2 nop
    mov eax, [bx+si]
    nop
    jmp short $+2
    times 2 nop
    xadd al, al
    nop
    jmp short $+2
    times 2 nop
    rol al, cl
    nop
    jmp short $+2
    times 2 nop
    shr dl, cl
    nop
    jmp short $+2
    times 2 nop
    movsd
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    cmpxchg dx, si
    xlatb
    shl ax, 2
    mov ah, 0xe8
    dec ah
    mov eax, [bx+si]
    xadd al, al
    rol al, cl
    shr dl, cl
    movsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    cmpxchg dx, si
    nop
    xlatb
    shl ax, 2
    nop
    mov ah, 0xe8
    dec ah
    nop
    mov eax, [bx+si]
    xadd al, al
    nop
    rol al, cl
    shr dl, cl
    nop
    movsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    cmpxchg dx, si
    xlatb
    nop
    shl ax, 2
    mov ah, 0xe8
    nop
    dec ah
    mov eax, [bx+si]
    nop
    xadd al, al
    rol al, cl
    nop
    shr dl, cl
    movsd
    nop
    call save1
    dec byte [PASS]
    jnz C123
; case 124
    mov word [CUR], T + 7936
    mov byte [PASS], 2
C124:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov eax, [0x9e6]
    nop
    jmp short $+2
    times 2 nop
    xadd ah, ch
    nop
    jmp short $+2
    times 2 nop
    mov ch, ah
    nop
    jmp short $+2
    times 2 nop
    mov si, 0x35c2
    nop
    jmp short $+2
    times 2 nop
    xchg si, bx
    nop
    jmp short $+2
    times 2 nop
    mov esi, esi
    nop
    jmp short $+2
    times 2 nop
    mov byte [bp+si], 0x99
    nop
    jmp short $+2
    times 2 nop
    sar dl, cl
    nop
    jmp short $+2
    times 2 nop
    xadd edx, edx
    nop
    jmp short $+2
    times 2 nop
    movsx ecx, dh
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov eax, [0x9e6]
    xadd ah, ch
    mov ch, ah
    mov si, 0x35c2
    xchg si, bx
    mov esi, esi
    mov byte [bp+si], 0x99
    sar dl, cl
    xadd edx, edx
    movsx ecx, dh
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov eax, [0x9e6]
    nop
    xadd ah, ch
    mov ch, ah
    nop
    mov si, 0x35c2
    xchg si, bx
    nop
    mov esi, esi
    mov byte [bp+si], 0x99
    nop
    sar dl, cl
    xadd edx, edx
    nop
    movsx ecx, dh
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov eax, [0x9e6]
    xadd ah, ch
    nop
    mov ch, ah
    mov si, 0x35c2
    nop
    xchg si, bx
    mov esi, esi
    nop
    mov byte [bp+si], 0x99
    sar dl, cl
    nop
    xadd edx, edx
    movsx ecx, dh
    nop
    call save1
    dec byte [PASS]
    jnz C124
; case 125
    mov word [CUR], T + 8000
    mov byte [PASS], 2
C125:
    call setup
    nop
    jmp short $+2
    times 2 nop
    aaa
    nop
    jmp short $+2
    times 2 nop
    add ah, ch
    nop
    jmp short $+2
    times 2 nop
    sbb ax, ax
    nop
    jmp short $+2
    times 2 nop
    salc
    nop
    jmp short $+2
    times 2 nop
    mov ah, 0x9a
    nop
    jmp short $+2
    times 2 nop
    salc
    nop
    jmp short $+2
    times 2 nop
    movsx edi, word [bx+di+2]
    nop
    jmp short $+2
    times 2 nop
    cmp [bp+di+67], ax
    nop
    jmp short $+2
    times 2 nop
    rcl bl, cl
    nop
    jmp short $+2
    times 2 nop
    cmpxchg dx, ax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    aaa
    add ah, ch
    sbb ax, ax
    salc
    mov ah, 0x9a
    salc
    movsx edi, word [bx+di+2]
    cmp [bp+di+67], ax
    rcl bl, cl
    cmpxchg dx, ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    aaa
    nop
    add ah, ch
    sbb ax, ax
    nop
    salc
    mov ah, 0x9a
    nop
    salc
    movsx edi, word [bx+di+2]
    nop
    cmp [bp+di+67], ax
    rcl bl, cl
    nop
    cmpxchg dx, ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    aaa
    add ah, ch
    nop
    sbb ax, ax
    salc
    nop
    mov ah, 0x9a
    salc
    nop
    movsx edi, word [bx+di+2]
    cmp [bp+di+67], ax
    nop
    rcl bl, cl
    cmpxchg dx, ax
    nop
    call save1
    dec byte [PASS]
    jnz C125
; case 126
    mov word [CUR], T + 8064
    mov byte [PASS], 2
C126:
    call setup
    nop
    jmp short $+2
    times 2 nop
    dec dl
    nop
    jmp short $+2
    times 2 nop
    aam
    nop
    jmp short $+2
    times 2 nop
    sub al, dl
    nop
    jmp short $+2
    times 2 nop
    sbb ah, 0x7f
    nop
    jmp short $+2
    times 2 nop
    sahf
    nop
    jmp short $+2
    times 2 nop
    mov cx, 0xc0d5
    nop
    jmp short $+2
    times 2 nop
    aam
    nop
    jmp short $+2
    times 2 nop
    movsd
    nop
    jmp short $+2
    times 2 nop
    mov cl, bl
    nop
    jmp short $+2
    times 2 nop
    movsx bx, cl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    dec dl
    aam
    sub al, dl
    sbb ah, 0x7f
    sahf
    mov cx, 0xc0d5
    aam
    movsd
    mov cl, bl
    movsx bx, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    dec dl
    nop
    aam
    sub al, dl
    nop
    sbb ah, 0x7f
    sahf
    nop
    mov cx, 0xc0d5
    aam
    nop
    movsd
    mov cl, bl
    nop
    movsx bx, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    dec dl
    aam
    nop
    sub al, dl
    sbb ah, 0x7f
    nop
    sahf
    mov cx, 0xc0d5
    nop
    aam
    movsd
    nop
    mov cl, bl
    movsx bx, cl
    nop
    call save1
    dec byte [PASS]
    jnz C126
; case 127
    mov word [CUR], T + 8128
    mov byte [PASS], 2
C127:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov eax, 0xf16447a9
    nop
    jmp short $+2
    times 2 nop
    rol al, cl
    nop
    jmp short $+2
    times 2 nop
    imul eax
    nop
    jmp short $+2
    times 2 nop
    imul eax, eax
    nop
    jmp short $+2
    times 2 nop
    mov ax, [0x782c]
    nop
    jmp short $+2
    times 2 nop
    adc ax, ax
    nop
    jmp short $+2
    times 2 nop
    xchg eax, ecx
    nop
    jmp short $+2
    times 2 nop
    xchg ebp, edi
    nop
    jmp short $+2
    times 2 nop
    adc ebp, [bp+di]
    nop
    jmp short $+2
    times 2 nop
    movzx edx, word [0xa532]
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov eax, 0xf16447a9
    rol al, cl
    imul eax
    imul eax, eax
    mov ax, [0x782c]
    adc ax, ax
    xchg eax, ecx
    xchg ebp, edi
    adc ebp, [bp+di]
    movzx edx, word [0xa532]
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov eax, 0xf16447a9
    nop
    rol al, cl
    imul eax
    nop
    imul eax, eax
    mov ax, [0x782c]
    nop
    adc ax, ax
    xchg eax, ecx
    nop
    xchg ebp, edi
    adc ebp, [bp+di]
    nop
    movzx edx, word [0xa532]
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov eax, 0xf16447a9
    rol al, cl
    nop
    imul eax
    imul eax, eax
    nop
    mov ax, [0x782c]
    adc ax, ax
    nop
    xchg eax, ecx
    xchg ebp, edi
    nop
    adc ebp, [bp+di]
    movzx edx, word [0xa532]
    nop
    call save1
    dec byte [PASS]
    jnz C127
; case 128
    mov word [CUR], T + 8192
    mov byte [PASS], 2
C128:
    call setup
    nop
    jmp short $+2
    times 2 nop
    sbb dh, dh
    nop
    jmp short $+2
    times 2 nop
    cmc
    nop
    jmp short $+2
    times 2 nop
    neg dh
    nop
    jmp short $+2
    times 2 nop
    rcl dx, cl
    nop
    jmp short $+2
    times 2 nop
    not ebp
    nop
    jmp short $+2
    times 2 nop
    xor [bp+di], dl
    nop
    jmp short $+2
    times 2 nop
    add [bp+di+100], esi
    nop
    jmp short $+2
    times 2 nop
    sbb dh, dh
    nop
    jmp short $+2
    times 2 nop
    sbb dx, dx
    nop
    jmp short $+2
    times 2 nop
    jz short $+3
    inc ax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    sbb dh, dh
    cmc
    neg dh
    rcl dx, cl
    not ebp
    xor [bp+di], dl
    add [bp+di+100], esi
    sbb dh, dh
    sbb dx, dx
    jz short $+3
    inc ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb dh, dh
    nop
    cmc
    neg dh
    nop
    rcl dx, cl
    not ebp
    nop
    xor [bp+di], dl
    add [bp+di+100], esi
    nop
    sbb dh, dh
    sbb dx, dx
    nop
    jz short $+3
    inc ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb dh, dh
    cmc
    nop
    neg dh
    rcl dx, cl
    nop
    not ebp
    xor [bp+di], dl
    nop
    add [bp+di+100], esi
    sbb dh, dh
    nop
    sbb dx, dx
    jz short $+3
    inc ax
    nop
    call save1
    dec byte [PASS]
    jnz C128
; case 129
    mov word [CUR], T + 8256
    mov byte [PASS], 2
C129:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xchg cx, ax
    nop
    jmp short $+2
    times 2 nop
    shl ch, 8
    nop
    jmp short $+2
    times 2 nop
    movsb
    nop
    jmp short $+2
    times 2 nop
    shl word [bx+si+0x37a8], 7
    nop
    jmp short $+2
    times 2 nop
    aam
    nop
    jmp short $+2
    times 2 nop
    xchg ax, di
    nop
    jmp short $+2
    times 2 nop
    mov ah, 0x91
    nop
    jmp short $+2
    times 2 nop
    neg eax
    nop
    jmp short $+2
    times 2 nop
    or eax, [0x9a30]
    nop
    jmp short $+2
    times 2 nop
    mul eax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xchg cx, ax
    shl ch, 8
    movsb
    shl word [bx+si+0x37a8], 7
    aam
    xchg ax, di
    mov ah, 0x91
    neg eax
    or eax, [0x9a30]
    mul eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    xchg cx, ax
    nop
    shl ch, 8
    movsb
    nop
    shl word [bx+si+0x37a8], 7
    aam
    nop
    xchg ax, di
    mov ah, 0x91
    nop
    neg eax
    or eax, [0x9a30]
    nop
    mul eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    xchg cx, ax
    shl ch, 8
    nop
    movsb
    shl word [bx+si+0x37a8], 7
    nop
    aam
    xchg ax, di
    nop
    mov ah, 0x91
    neg eax
    nop
    or eax, [0x9a30]
    mul eax
    nop
    call save1
    dec byte [PASS]
    jnz C129
; case 130
    mov word [CUR], T + 8320
    mov byte [PASS], 2
C130:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov byte [bp+di], 0xfb
    nop
    jmp short $+2
    times 2 nop
    sahf
    nop
    jmp short $+2
    times 2 nop
    adc bp, [0xcde]
    nop
    jmp short $+2
    times 2 nop
    movsx edx, dl
    nop
    jmp short $+2
    times 2 nop
    imul edx
    nop
    jmp short $+2
    times 2 nop
    adc cl, ah
    nop
    jmp short $+2
    times 2 nop
    ror ah, 3
    nop
    jmp short $+2
    times 2 nop
    xchg ax, bx
    nop
    jmp short $+2
    times 2 nop
    not ah
    nop
    jmp short $+2
    times 2 nop
    rol eax, cl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov byte [bp+di], 0xfb
    sahf
    adc bp, [0xcde]
    movsx edx, dl
    imul edx
    adc cl, ah
    ror ah, 3
    xchg ax, bx
    not ah
    rol eax, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov byte [bp+di], 0xfb
    nop
    sahf
    adc bp, [0xcde]
    nop
    movsx edx, dl
    imul edx
    nop
    adc cl, ah
    ror ah, 3
    nop
    xchg ax, bx
    not ah
    nop
    rol eax, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov byte [bp+di], 0xfb
    sahf
    nop
    adc bp, [0xcde]
    movsx edx, dl
    nop
    imul edx
    adc cl, ah
    nop
    ror ah, 3
    xchg ax, bx
    nop
    not ah
    rol eax, cl
    nop
    call save1
    dec byte [PASS]
    jnz C130
; case 131
    mov word [CUR], T + 8384
    mov byte [PASS], 2
C131:
    call setup
    nop
    jmp short $+2
    times 2 nop
    sbb esi, esi
    nop
    jmp short $+2
    times 2 nop
    aam
    nop
    jmp short $+2
    times 2 nop
    cmp ah, 0x7f
    nop
    jmp short $+2
    times 2 nop
    and ah, al
    nop
    jmp short $+2
    times 2 nop
    cmpxchg ah, dh
    nop
    jmp short $+2
    times 2 nop
    mov al, [bx+di]
    nop
    jmp short $+2
    times 2 nop
    sbb ah, 0x7f
    nop
    jmp short $+2
    times 2 nop
    cmpxchg eax, eax
    nop
    jmp short $+2
    times 2 nop
    mov ax, [si+0x2fe9]
    nop
    jmp short $+2
    times 2 nop
    pop ax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    sbb esi, esi
    aam
    cmp ah, 0x7f
    and ah, al
    cmpxchg ah, dh
    mov al, [bx+di]
    sbb ah, 0x7f
    cmpxchg eax, eax
    mov ax, [si+0x2fe9]
    pop ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb esi, esi
    nop
    aam
    cmp ah, 0x7f
    nop
    and ah, al
    cmpxchg ah, dh
    nop
    mov al, [bx+di]
    sbb ah, 0x7f
    nop
    cmpxchg eax, eax
    mov ax, [si+0x2fe9]
    nop
    pop ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb esi, esi
    aam
    nop
    cmp ah, 0x7f
    and ah, al
    nop
    cmpxchg ah, dh
    mov al, [bx+di]
    nop
    sbb ah, 0x7f
    cmpxchg eax, eax
    nop
    mov ax, [si+0x2fe9]
    pop ax
    nop
    call save1
    dec byte [PASS]
    jnz C131
; case 132
    mov word [CUR], T + 8448
    mov byte [PASS], 2
C132:
    call setup
    nop
    jmp short $+2
    times 2 nop
    cmpxchg ah, dh
    nop
    jmp short $+2
    times 2 nop
    adc [0x2d3f], al
    nop
    jmp short $+2
    times 2 nop
    movsx edi, al
    nop
    jmp short $+2
    times 2 nop
    mov [bp+di], eax
    nop
    jmp short $+2
    times 2 nop
    xlatb
    nop
    jmp short $+2
    times 2 nop
    mov edi, 0x66c2f6e1
    nop
    jmp short $+2
    times 2 nop
    sub edi, ebx
    nop
    jmp short $+2
    times 2 nop
    movzx edi, bh
    nop
    jmp short $+2
    times 2 nop
    push word [bp+di+110]
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    cmpxchg ah, dh
    adc [0x2d3f], al
    movsx edi, al
    mov [bp+di], eax
    xlatb
    mov edi, 0x66c2f6e1
    sub edi, ebx
    movzx edi, bh
    push word [bp+di+110]
    lodsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    cmpxchg ah, dh
    nop
    adc [0x2d3f], al
    movsx edi, al
    nop
    mov [bp+di], eax
    xlatb
    nop
    mov edi, 0x66c2f6e1
    sub edi, ebx
    nop
    movzx edi, bh
    push word [bp+di+110]
    nop
    lodsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    cmpxchg ah, dh
    adc [0x2d3f], al
    nop
    movsx edi, al
    mov [bp+di], eax
    nop
    xlatb
    mov edi, 0x66c2f6e1
    nop
    sub edi, ebx
    movzx edi, bh
    nop
    push word [bp+di+110]
    lodsd
    nop
    call save1
    dec byte [PASS]
    jnz C132
; case 133
    mov word [CUR], T + 8512
    mov byte [PASS], 2
C133:
    call setup
    nop
    jmp short $+2
    times 2 nop
    shr bh, cl
    nop
    jmp short $+2
    times 2 nop
    stc
    nop
    jmp short $+2
    times 2 nop
    cmpxchg ebx, eax
    nop
    jmp short $+2
    times 2 nop
    mov ecx, [bx+si]
    nop
    jmp short $+2
    times 2 nop
    sbb [0xd0e6], cx
    nop
    jmp short $+2
    times 2 nop
    das
    nop
    jmp short $+2
    times 2 nop
    dec eax
    nop
    jmp short $+2
    times 2 nop
    imul ax, ax
    nop
    jmp short $+2
    times 2 nop
    sahf
    nop
    jmp short $+2
    times 2 nop
    not ax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    shr bh, cl
    stc
    cmpxchg ebx, eax
    mov ecx, [bx+si]
    sbb [0xd0e6], cx
    das
    dec eax
    imul ax, ax
    sahf
    not ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    shr bh, cl
    nop
    stc
    cmpxchg ebx, eax
    nop
    mov ecx, [bx+si]
    sbb [0xd0e6], cx
    nop
    das
    dec eax
    nop
    imul ax, ax
    sahf
    nop
    not ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    shr bh, cl
    stc
    nop
    cmpxchg ebx, eax
    mov ecx, [bx+si]
    nop
    sbb [0xd0e6], cx
    das
    nop
    dec eax
    imul ax, ax
    nop
    sahf
    not ax
    nop
    call save1
    dec byte [PASS]
    jnz C133
; case 134
    mov word [CUR], T + 8576
    mov byte [PASS], 2
C134:
    call setup
    nop
    jmp short $+2
    times 2 nop
    bsf edi, esi
    nop
    jmp short $+2
    times 2 nop
    sub di, di
    nop
    jmp short $+2
    times 2 nop
    mov ch, [0x3a90]
    nop
    jmp short $+2
    times 2 nop
    xor ecx, 0x17
    nop
    jmp short $+2
    times 2 nop
    mov ch, dl
    nop
    jmp short $+2
    times 2 nop
    mov ecx, ecx
    nop
    jmp short $+2
    times 2 nop
    and cl, 0x7f
    nop
    jmp short $+2
    times 2 nop
    mul cl
    nop
    jmp short $+2
    times 2 nop
    cmp al, [0x242b]
    nop
    jmp short $+2
    times 2 nop
    add ah, 0xcb
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    bsf edi, esi
    sub di, di
    mov ch, [0x3a90]
    xor ecx, 0x17
    mov ch, dl
    mov ecx, ecx
    and cl, 0x7f
    mul cl
    cmp al, [0x242b]
    add ah, 0xcb
    call save1
    align 16, nop
    times 13 nop
    call setup
    bsf edi, esi
    nop
    sub di, di
    mov ch, [0x3a90]
    nop
    xor ecx, 0x17
    mov ch, dl
    nop
    mov ecx, ecx
    and cl, 0x7f
    nop
    mul cl
    cmp al, [0x242b]
    nop
    add ah, 0xcb
    call save1
    align 16, nop
    times 13 nop
    call setup
    bsf edi, esi
    sub di, di
    nop
    mov ch, [0x3a90]
    xor ecx, 0x17
    nop
    mov ch, dl
    mov ecx, ecx
    nop
    and cl, 0x7f
    mul cl
    nop
    cmp al, [0x242b]
    add ah, 0xcb
    nop
    call save1
    dec byte [PASS]
    jnz C134
; case 135
    mov word [CUR], T + 8640
    mov byte [PASS], 2
C135:
    call setup
    nop
    jmp short $+2
    times 2 nop
    sbb esi, esi
    nop
    jmp short $+2
    times 2 nop
    mov [bp+si+81], bl
    nop
    jmp short $+2
    times 2 nop
    xlatb
    nop
    jmp short $+2
    times 2 nop
    shr word [si+119], 5
    nop
    jmp short $+2
    times 2 nop
    inc ah
    nop
    jmp short $+2
    times 2 nop
    not ax
    nop
    jmp short $+2
    times 2 nop
    movsx eax, word [0x77f9]
    nop
    jmp short $+2
    times 2 nop
    imul edi, eax
    nop
    jmp short $+2
    times 2 nop
    aaa
    nop
    jmp short $+2
    times 2 nop
    setl al
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    sbb esi, esi
    mov [bp+si+81], bl
    xlatb
    shr word [si+119], 5
    inc ah
    not ax
    movsx eax, word [0x77f9]
    imul edi, eax
    aaa
    setl al
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb esi, esi
    nop
    mov [bp+si+81], bl
    xlatb
    nop
    shr word [si+119], 5
    inc ah
    nop
    not ax
    movsx eax, word [0x77f9]
    nop
    imul edi, eax
    aaa
    nop
    setl al
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb esi, esi
    mov [bp+si+81], bl
    nop
    xlatb
    shr word [si+119], 5
    nop
    inc ah
    not ax
    nop
    movsx eax, word [0x77f9]
    imul edi, eax
    nop
    aaa
    setl al
    nop
    call save1
    dec byte [PASS]
    jnz C135
; case 136
    mov word [CUR], T + 8704
    mov byte [PASS], 2
C136:
    call setup
    nop
    jmp short $+2
    times 2 nop
    stosb
    nop
    jmp short $+2
    times 2 nop
    xor ch, 0xb0
    nop
    jmp short $+2
    times 2 nop
    xadd esi, ecx
    nop
    jmp short $+2
    times 2 nop
    movzx esi, word [bp+si]
    nop
    jmp short $+2
    times 2 nop
    xadd ah, cl
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    shr ax, cl
    nop
    jmp short $+2
    times 2 nop
    sbb al, al
    nop
    jmp short $+2
    times 2 nop
    xchg esi, edx
    nop
    jmp short $+2
    times 2 nop
    sub eax, edx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    stosb
    xor ch, 0xb0
    xadd esi, ecx
    movzx esi, word [bp+si]
    xadd ah, cl
    lodsd
    shr ax, cl
    sbb al, al
    xchg esi, edx
    sub eax, edx
    call save1
    align 16, nop
    times 13 nop
    call setup
    stosb
    nop
    xor ch, 0xb0
    xadd esi, ecx
    nop
    movzx esi, word [bp+si]
    xadd ah, cl
    nop
    lodsd
    shr ax, cl
    nop
    sbb al, al
    xchg esi, edx
    nop
    sub eax, edx
    call save1
    align 16, nop
    times 13 nop
    call setup
    stosb
    xor ch, 0xb0
    nop
    xadd esi, ecx
    movzx esi, word [bp+si]
    nop
    xadd ah, cl
    lodsd
    nop
    shr ax, cl
    sbb al, al
    nop
    xchg esi, edx
    sub eax, edx
    nop
    call save1
    dec byte [PASS]
    jnz C136
; case 137
    mov word [CUR], T + 8768
    mov byte [PASS], 2
C137:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xlatb
    nop
    jmp short $+2
    times 2 nop
    ror eax, cl
    nop
    jmp short $+2
    times 2 nop
    sar ax, cl
    nop
    jmp short $+2
    times 2 nop
    mul al
    nop
    jmp short $+2
    times 2 nop
    xchg eax, ebp
    nop
    jmp short $+2
    times 2 nop
    xadd ah, dl
    nop
    jmp short $+2
    times 2 nop
    mov dx, 0xe94b
    nop
    jmp short $+2
    times 2 nop
    imul edx
    nop
    jmp short $+2
    times 2 nop
    imul al
    nop
    jmp short $+2
    times 2 nop
    stosd
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xlatb
    ror eax, cl
    sar ax, cl
    mul al
    xchg eax, ebp
    xadd ah, dl
    mov dx, 0xe94b
    imul edx
    imul al
    stosd
    call save1
    align 16, nop
    times 13 nop
    call setup
    xlatb
    nop
    ror eax, cl
    sar ax, cl
    nop
    mul al
    xchg eax, ebp
    nop
    xadd ah, dl
    mov dx, 0xe94b
    nop
    imul edx
    imul al
    nop
    stosd
    call save1
    align 16, nop
    times 13 nop
    call setup
    xlatb
    ror eax, cl
    nop
    sar ax, cl
    mul al
    nop
    xchg eax, ebp
    xadd ah, dl
    nop
    mov dx, 0xe94b
    imul edx
    nop
    imul al
    stosd
    nop
    call save1
    dec byte [PASS]
    jnz C137
; case 138
    mov word [CUR], T + 8832
    mov byte [PASS], 2
C138:
    call setup
    nop
    jmp short $+2
    times 2 nop
    imul edi, ebp
    nop
    jmp short $+2
    times 2 nop
    inc bh
    nop
    jmp short $+2
    times 2 nop
    and bh, [bp+si]
    nop
    jmp short $+2
    times 2 nop
    xchg bl, [bx+di+88]
    nop
    jmp short $+2
    times 2 nop
    rol ebx, 2
    nop
    jmp short $+2
    times 2 nop
    sbb bh, bl
    nop
    jmp short $+2
    times 2 nop
    xadd ax, cx
    nop
    jmp short $+2
    times 2 nop
    stosd
    nop
    jmp short $+2
    times 2 nop
    ror edi, 2
    nop
    jmp short $+2
    times 2 nop
    cwd
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    imul edi, ebp
    inc bh
    and bh, [bp+si]
    xchg bl, [bx+di+88]
    rol ebx, 2
    sbb bh, bl
    xadd ax, cx
    stosd
    ror edi, 2
    cwd
    call save1
    align 16, nop
    times 13 nop
    call setup
    imul edi, ebp
    nop
    inc bh
    and bh, [bp+si]
    nop
    xchg bl, [bx+di+88]
    rol ebx, 2
    nop
    sbb bh, bl
    xadd ax, cx
    nop
    stosd
    ror edi, 2
    nop
    cwd
    call save1
    align 16, nop
    times 13 nop
    call setup
    imul edi, ebp
    inc bh
    nop
    and bh, [bp+si]
    xchg bl, [bx+di+88]
    nop
    rol ebx, 2
    sbb bh, bl
    nop
    xadd ax, cx
    stosd
    nop
    ror edi, 2
    cwd
    nop
    call save1
    dec byte [PASS]
    jnz C138
; case 139
    mov word [CUR], T + 8896
    mov byte [PASS], 2
C139:
    call setup
    nop
    jmp short $+2
    times 2 nop
    inc dx
    nop
    jmp short $+2
    times 2 nop
    lodsb
    nop
    jmp short $+2
    times 2 nop
    setnc ch
    nop
    jmp short $+2
    times 2 nop
    xchg cx, bx
    nop
    jmp short $+2
    times 2 nop
    rcr bx, 3
    nop
    jmp short $+2
    times 2 nop
    aad
    nop
    jmp short $+2
    times 2 nop
    rol eax, cl
    nop
    jmp short $+2
    times 2 nop
    sbb eax, eax
    nop
    jmp short $+2
    times 2 nop
    mov ax, 0x5af9
    nop
    jmp short $+2
    times 2 nop
    shl ax, 2
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    inc dx
    lodsb
    setnc ch
    xchg cx, bx
    rcr bx, 3
    aad
    rol eax, cl
    sbb eax, eax
    mov ax, 0x5af9
    shl ax, 2
    call save1
    align 16, nop
    times 13 nop
    call setup
    inc dx
    nop
    lodsb
    setnc ch
    nop
    xchg cx, bx
    rcr bx, 3
    nop
    aad
    rol eax, cl
    nop
    sbb eax, eax
    mov ax, 0x5af9
    nop
    shl ax, 2
    call save1
    align 16, nop
    times 13 nop
    call setup
    inc dx
    lodsb
    nop
    setnc ch
    xchg cx, bx
    nop
    rcr bx, 3
    aad
    nop
    rol eax, cl
    sbb eax, eax
    nop
    mov ax, 0x5af9
    shl ax, 2
    nop
    call save1
    dec byte [PASS]
    jnz C139
; case 140
    mov word [CUR], T + 8960
    mov byte [PASS], 2
C140:
    call setup
    nop
    jmp short $+2
    times 2 nop
    lahf
    nop
    jmp short $+2
    times 2 nop
    or [bp+si], ax
    nop
    jmp short $+2
    times 2 nop
    cbw
    nop
    jmp short $+2
    times 2 nop
    salc
    nop
    jmp short $+2
    times 2 nop
    lodsb
    nop
    jmp short $+2
    times 2 nop
    mov eax, eax
    nop
    jmp short $+2
    times 2 nop
    mov ax, [0xbb0a]
    nop
    jmp short $+2
    times 2 nop
    bt ax, ax
    nop
    jmp short $+2
    times 2 nop
    adc eax, eax
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    lahf
    or [bp+si], ax
    cbw
    salc
    lodsb
    mov eax, eax
    mov ax, [0xbb0a]
    bt ax, ax
    adc eax, eax
    lodsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    lahf
    nop
    or [bp+si], ax
    cbw
    nop
    salc
    lodsb
    nop
    mov eax, eax
    mov ax, [0xbb0a]
    nop
    bt ax, ax
    adc eax, eax
    nop
    lodsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    lahf
    or [bp+si], ax
    nop
    cbw
    salc
    nop
    lodsb
    mov eax, eax
    nop
    mov ax, [0xbb0a]
    bt ax, ax
    nop
    adc eax, eax
    lodsd
    nop
    call save1
    dec byte [PASS]
    jnz C140
; case 141
    mov word [CUR], T + 9024
    mov byte [PASS], 2
C141:
    call setup
    nop
    jmp short $+2
    times 2 nop
    bts eax, ebx
    nop
    jmp short $+2
    times 2 nop
    rcr si, 1
    nop
    jmp short $+2
    times 2 nop
    sar si, cl
    nop
    jmp short $+2
    times 2 nop
    xadd si, bp
    nop
    jmp short $+2
    times 2 nop
    xchg bp, bp
    nop
    jmp short $+2
    times 2 nop
    cmp ebp, 0x60
    nop
    jmp short $+2
    times 2 nop
    setc al
    nop
    jmp short $+2
    times 2 nop
    mov al, cl
    nop
    jmp short $+2
    times 2 nop
    imul ax
    nop
    jmp short $+2
    times 2 nop
    sbb ah, ah
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    bts eax, ebx
    rcr si, 1
    sar si, cl
    xadd si, bp
    xchg bp, bp
    cmp ebp, 0x60
    setc al
    mov al, cl
    imul ax
    sbb ah, ah
    call save1
    align 16, nop
    times 13 nop
    call setup
    bts eax, ebx
    nop
    rcr si, 1
    sar si, cl
    nop
    xadd si, bp
    xchg bp, bp
    nop
    cmp ebp, 0x60
    setc al
    nop
    mov al, cl
    imul ax
    nop
    sbb ah, ah
    call save1
    align 16, nop
    times 13 nop
    call setup
    bts eax, ebx
    rcr si, 1
    nop
    sar si, cl
    xadd si, bp
    nop
    xchg bp, bp
    cmp ebp, 0x60
    nop
    setc al
    mov al, cl
    nop
    imul ax
    sbb ah, ah
    nop
    call save1
    dec byte [PASS]
    jnz C141
; case 142
    mov word [CUR], T + 9088
    mov byte [PASS], 2
C142:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov bh, 0x11
    nop
    jmp short $+2
    times 2 nop
    xchg bx, [0x511a]
    nop
    jmp short $+2
    times 2 nop
    xchg bl, dh
    nop
    jmp short $+2
    times 2 nop
    add byte [bx+di], 0x5d
    nop
    jmp short $+2
    times 2 nop
    movsx ecx, byte [0x77f6]
    nop
    jmp short $+2
    times 2 nop
    xlatb
    nop
    jmp short $+2
    times 2 nop
    mov al, [0x940c]
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    imul bx, ax
    nop
    jmp short $+2
    times 2 nop
    xlatb
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov bh, 0x11
    xchg bx, [0x511a]
    xchg bl, dh
    add byte [bx+di], 0x5d
    movsx ecx, byte [0x77f6]
    xlatb
    mov al, [0x940c]
    lodsd
    imul bx, ax
    xlatb
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov bh, 0x11
    nop
    xchg bx, [0x511a]
    xchg bl, dh
    nop
    add byte [bx+di], 0x5d
    movsx ecx, byte [0x77f6]
    nop
    xlatb
    mov al, [0x940c]
    nop
    lodsd
    imul bx, ax
    nop
    xlatb
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov bh, 0x11
    xchg bx, [0x511a]
    nop
    xchg bl, dh
    add byte [bx+di], 0x5d
    nop
    movsx ecx, byte [0x77f6]
    xlatb
    nop
    mov al, [0x940c]
    lodsd
    nop
    imul bx, ax
    xlatb
    nop
    call save1
    dec byte [PASS]
    jnz C142
; case 143
    mov word [CUR], T + 9152
    mov byte [PASS], 2
C143:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xadd dx, dx
    nop
    jmp short $+2
    times 2 nop
    adc cx, dx
    nop
    jmp short $+2
    times 2 nop
    adc ecx, 0x8
    nop
    jmp short $+2
    times 2 nop
    xchg ecx, edx
    nop
    jmp short $+2
    times 2 nop
    bsr ebx, ecx
    nop
    jmp short $+2
    times 2 nop
    inc bh
    nop
    jmp short $+2
    times 2 nop
    mov ah, 0x25
    nop
    jmp short $+2
    times 2 nop
    setz al
    nop
    jmp short $+2
    times 2 nop
    mov [0xc245], al
    nop
    jmp short $+2
    times 2 nop
    add ax, 0x7f
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xadd dx, dx
    adc cx, dx
    adc ecx, 0x8
    xchg ecx, edx
    bsr ebx, ecx
    inc bh
    mov ah, 0x25
    setz al
    mov [0xc245], al
    add ax, 0x7f
    call save1
    align 16, nop
    times 13 nop
    call setup
    xadd dx, dx
    nop
    adc cx, dx
    adc ecx, 0x8
    nop
    xchg ecx, edx
    bsr ebx, ecx
    nop
    inc bh
    mov ah, 0x25
    nop
    setz al
    mov [0xc245], al
    nop
    add ax, 0x7f
    call save1
    align 16, nop
    times 13 nop
    call setup
    xadd dx, dx
    adc cx, dx
    nop
    adc ecx, 0x8
    xchg ecx, edx
    nop
    bsr ebx, ecx
    inc bh
    nop
    mov ah, 0x25
    setz al
    nop
    mov [0xc245], al
    add ax, 0x7f
    nop
    call save1
    dec byte [PASS]
    jnz C143
; case 144
    mov word [CUR], T + 9216
    mov byte [PASS], 2
C144:
    call setup
    nop
    jmp short $+2
    times 2 nop
    add si, [0xeba3]
    nop
    jmp short $+2
    times 2 nop
    mov ah, [bp+si+17]
    nop
    jmp short $+2
    times 2 nop
    jz short $+3
    inc dx
    nop
    jmp short $+2
    times 2 nop
    and dx, 0x7f
    nop
    jmp short $+2
    times 2 nop
    rcr dl, cl
    nop
    jmp short $+2
    times 2 nop
    daa
    nop
    jmp short $+2
    times 2 nop
    cmpxchg eax, ebx
    nop
    jmp short $+2
    times 2 nop
    movzx ebx, ah
    nop
    jmp short $+2
    times 2 nop
    add bl, 0x1
    nop
    jmp short $+2
    times 2 nop
    movsd
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    add si, [0xeba3]
    mov ah, [bp+si+17]
    jz short $+3
    inc dx
    and dx, 0x7f
    rcr dl, cl
    daa
    cmpxchg eax, ebx
    movzx ebx, ah
    add bl, 0x1
    movsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    add si, [0xeba3]
    nop
    mov ah, [bp+si+17]
    jz short $+3
    inc dx
    nop
    and dx, 0x7f
    rcr dl, cl
    nop
    daa
    cmpxchg eax, ebx
    nop
    movzx ebx, ah
    add bl, 0x1
    nop
    movsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    add si, [0xeba3]
    mov ah, [bp+si+17]
    nop
    jz short $+3
    inc dx
    and dx, 0x7f
    nop
    rcr dl, cl
    daa
    nop
    cmpxchg eax, ebx
    movzx ebx, ah
    nop
    add bl, 0x1
    movsd
    nop
    call save1
    dec byte [PASS]
    jnz C144
; case 145
    mov word [CUR], T + 9280
    mov byte [PASS], 2
C145:
    call setup
    nop
    jmp short $+2
    times 2 nop
    xor bl, [0xbf03]
    nop
    jmp short $+2
    times 2 nop
    cmpxchg ebx, edi
    nop
    jmp short $+2
    times 2 nop
    neg bl
    nop
    jmp short $+2
    times 2 nop
    or ebx, ebx
    nop
    jmp short $+2
    times 2 nop
    stosd
    nop
    jmp short $+2
    times 2 nop
    mov ch, bh
    nop
    jmp short $+2
    times 2 nop
    cmp cx, dx
    nop
    jmp short $+2
    times 2 nop
    xadd dx, cx
    nop
    jmp short $+2
    times 2 nop
    movsx cx, byte [0xeb15]
    nop
    jmp short $+2
    times 2 nop
    sub ecx, 0x7f
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    xor bl, [0xbf03]
    cmpxchg ebx, edi
    neg bl
    or ebx, ebx
    stosd
    mov ch, bh
    cmp cx, dx
    xadd dx, cx
    movsx cx, byte [0xeb15]
    sub ecx, 0x7f
    call save1
    align 16, nop
    times 13 nop
    call setup
    xor bl, [0xbf03]
    nop
    cmpxchg ebx, edi
    neg bl
    nop
    or ebx, ebx
    stosd
    nop
    mov ch, bh
    cmp cx, dx
    nop
    xadd dx, cx
    movsx cx, byte [0xeb15]
    nop
    sub ecx, 0x7f
    call save1
    align 16, nop
    times 13 nop
    call setup
    xor bl, [0xbf03]
    cmpxchg ebx, edi
    nop
    neg bl
    or ebx, ebx
    nop
    stosd
    mov ch, bh
    nop
    cmp cx, dx
    xadd dx, cx
    nop
    movsx cx, byte [0xeb15]
    sub ecx, 0x7f
    nop
    call save1
    dec byte [PASS]
    jnz C145
; case 146
    mov word [CUR], T + 9344
    mov byte [PASS], 2
C146:
    call setup
    nop
    jmp short $+2
    times 2 nop
    sbb cx, [bp+di]
    nop
    jmp short $+2
    times 2 nop
    dec ch
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    aad 49
    nop
    jmp short $+2
    times 2 nop
    xlatb
    nop
    jmp short $+2
    times 2 nop
    sbb ax, ax
    nop
    jmp short $+2
    times 2 nop
    movzx ebx, ax
    nop
    jmp short $+2
    times 2 nop
    stosb
    nop
    jmp short $+2
    times 2 nop
    sar dword [di+26], cl
    nop
    jmp short $+2
    times 2 nop
    neg bh
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    sbb cx, [bp+di]
    dec ch
    lodsd
    aad 49
    xlatb
    sbb ax, ax
    movzx ebx, ax
    stosb
    sar dword [di+26], cl
    neg bh
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb cx, [bp+di]
    nop
    dec ch
    lodsd
    nop
    aad 49
    xlatb
    nop
    sbb ax, ax
    movzx ebx, ax
    nop
    stosb
    sar dword [di+26], cl
    nop
    neg bh
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb cx, [bp+di]
    dec ch
    nop
    lodsd
    aad 49
    nop
    xlatb
    sbb ax, ax
    nop
    movzx ebx, ax
    stosb
    nop
    sar dword [di+26], cl
    neg bh
    nop
    call save1
    dec byte [PASS]
    jnz C146
; case 147
    mov word [CUR], T + 9408
    mov byte [PASS], 2
C147:
    call setup
    nop
    jmp short $+2
    times 2 nop
    movzx ecx, bx
    nop
    jmp short $+2
    times 2 nop
    rcr si, 1
    nop
    jmp short $+2
    times 2 nop
    movsx ebp, bh
    nop
    jmp short $+2
    times 2 nop
    sbb bp, bp
    nop
    jmp short $+2
    times 2 nop
    mov [0x29ea], cl
    nop
    jmp short $+2
    times 2 nop
    sbb esi, ebp
    nop
    jmp short $+2
    times 2 nop
    sar dh, cl
    nop
    jmp short $+2
    times 2 nop
    rol ah, cl
    nop
    jmp short $+2
    times 2 nop
    inc ah
    nop
    jmp short $+2
    times 2 nop
    bts ax, ax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    movzx ecx, bx
    rcr si, 1
    movsx ebp, bh
    sbb bp, bp
    mov [0x29ea], cl
    sbb esi, ebp
    sar dh, cl
    rol ah, cl
    inc ah
    bts ax, ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    movzx ecx, bx
    nop
    rcr si, 1
    movsx ebp, bh
    nop
    sbb bp, bp
    mov [0x29ea], cl
    nop
    sbb esi, ebp
    sar dh, cl
    nop
    rol ah, cl
    inc ah
    nop
    bts ax, ax
    call save1
    align 16, nop
    times 13 nop
    call setup
    movzx ecx, bx
    rcr si, 1
    nop
    movsx ebp, bh
    sbb bp, bp
    nop
    mov [0x29ea], cl
    sbb esi, ebp
    nop
    sar dh, cl
    rol ah, cl
    nop
    inc ah
    bts ax, ax
    nop
    call save1
    dec byte [PASS]
    jnz C147
; case 148
    mov word [CUR], T + 9472
    mov byte [PASS], 2
C148:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov [0xab8a], cl
    nop
    jmp short $+2
    times 2 nop
    rcr ebp, 1
    nop
    jmp short $+2
    times 2 nop
    neg dl
    nop
    jmp short $+2
    times 2 nop
    xor dl, 0x1
    nop
    jmp short $+2
    times 2 nop
    adc dl, dh
    nop
    jmp short $+2
    times 2 nop
    shld edx, esi, cl
    nop
    jmp short $+2
    times 2 nop
    movsx dx, byte [0xefd9]
    nop
    jmp short $+2
    times 2 nop
    xor dh, 0x55
    nop
    jmp short $+2
    times 2 nop
    inc edx
    nop
    jmp short $+2
    times 2 nop
    imul dx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov [0xab8a], cl
    rcr ebp, 1
    neg dl
    xor dl, 0x1
    adc dl, dh
    shld edx, esi, cl
    movsx dx, byte [0xefd9]
    xor dh, 0x55
    inc edx
    imul dx
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [0xab8a], cl
    nop
    rcr ebp, 1
    neg dl
    nop
    xor dl, 0x1
    adc dl, dh
    nop
    shld edx, esi, cl
    movsx dx, byte [0xefd9]
    nop
    xor dh, 0x55
    inc edx
    nop
    imul dx
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [0xab8a], cl
    rcr ebp, 1
    nop
    neg dl
    xor dl, 0x1
    nop
    adc dl, dh
    shld edx, esi, cl
    nop
    movsx dx, byte [0xefd9]
    xor dh, 0x55
    nop
    inc edx
    imul dx
    nop
    call save1
    dec byte [PASS]
    jnz C148
; case 149
    mov word [CUR], T + 9536
    mov byte [PASS], 2
C149:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mul al
    nop
    jmp short $+2
    times 2 nop
    ror bp, 3
    nop
    jmp short $+2
    times 2 nop
    or bp, [0x2a02]
    nop
    jmp short $+2
    times 2 nop
    mov eax, ebp
    nop
    jmp short $+2
    times 2 nop
    mov bh, dh
    nop
    jmp short $+2
    times 2 nop
    cmpxchg cx, si
    nop
    jmp short $+2
    times 2 nop
    movsd
    nop
    jmp short $+2
    times 2 nop
    stc
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    xchg ax, bx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mul al
    ror bp, 3
    or bp, [0x2a02]
    mov eax, ebp
    mov bh, dh
    cmpxchg cx, si
    movsd
    stc
    lodsd
    xchg ax, bx
    call save1
    align 16, nop
    times 13 nop
    call setup
    mul al
    nop
    ror bp, 3
    or bp, [0x2a02]
    nop
    mov eax, ebp
    mov bh, dh
    nop
    cmpxchg cx, si
    movsd
    nop
    stc
    lodsd
    nop
    xchg ax, bx
    call save1
    align 16, nop
    times 13 nop
    call setup
    mul al
    ror bp, 3
    nop
    or bp, [0x2a02]
    mov eax, ebp
    nop
    mov bh, dh
    cmpxchg cx, si
    nop
    movsd
    stc
    nop
    lodsd
    xchg ax, bx
    nop
    call save1
    dec byte [PASS]
    jnz C149
; case 150
    mov word [CUR], T + 9600
    mov byte [PASS], 2
C150:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov dx, dx
    nop
    jmp short $+2
    times 2 nop
    sahf
    nop
    jmp short $+2
    times 2 nop
    sbb di, dx
    nop
    jmp short $+2
    times 2 nop
    mov ecx, [di]
    nop
    jmp short $+2
    times 2 nop
    cmc
    nop
    jmp short $+2
    times 2 nop
    mov al, [bx+di]
    nop
    jmp short $+2
    times 2 nop
    imul ecx, eax
    nop
    jmp short $+2
    times 2 nop
    or cl, 0x7f
    nop
    jmp short $+2
    times 2 nop
    not ch
    nop
    jmp short $+2
    times 2 nop
    setnc ah
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov dx, dx
    sahf
    sbb di, dx
    mov ecx, [di]
    cmc
    mov al, [bx+di]
    imul ecx, eax
    or cl, 0x7f
    not ch
    setnc ah
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov dx, dx
    nop
    sahf
    sbb di, dx
    nop
    mov ecx, [di]
    cmc
    nop
    mov al, [bx+di]
    imul ecx, eax
    nop
    or cl, 0x7f
    not ch
    nop
    setnc ah
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov dx, dx
    sahf
    nop
    sbb di, dx
    mov ecx, [di]
    nop
    cmc
    mov al, [bx+di]
    nop
    imul ecx, eax
    or cl, 0x7f
    nop
    not ch
    setnc ah
    nop
    call save1
    dec byte [PASS]
    jnz C150
; case 151
    mov word [CUR], T + 9664
    mov byte [PASS], 2
C151:
    call setup
    nop
    jmp short $+2
    times 2 nop
    not ax
    nop
    jmp short $+2
    times 2 nop
    rol ah, 8
    nop
    jmp short $+2
    times 2 nop
    shl ax, cl
    nop
    jmp short $+2
    times 2 nop
    xadd al, al
    nop
    jmp short $+2
    times 2 nop
    shr al, 8
    nop
    jmp short $+2
    times 2 nop
    daa
    nop
    jmp short $+2
    times 2 nop
    mov [0x9e7c], ax
    nop
    jmp short $+2
    times 2 nop
    xadd ax, di
    nop
    jmp short $+2
    times 2 nop
    sar ax, cl
    nop
    jmp short $+2
    times 2 nop
    bsr edi, eax
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    not ax
    rol ah, 8
    shl ax, cl
    xadd al, al
    shr al, 8
    daa
    mov [0x9e7c], ax
    xadd ax, di
    sar ax, cl
    bsr edi, eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    not ax
    nop
    rol ah, 8
    shl ax, cl
    nop
    xadd al, al
    shr al, 8
    nop
    daa
    mov [0x9e7c], ax
    nop
    xadd ax, di
    sar ax, cl
    nop
    bsr edi, eax
    call save1
    align 16, nop
    times 13 nop
    call setup
    not ax
    rol ah, 8
    nop
    shl ax, cl
    xadd al, al
    nop
    shr al, 8
    daa
    nop
    mov [0x9e7c], ax
    xadd ax, di
    nop
    sar ax, cl
    bsr edi, eax
    nop
    call save1
    dec byte [PASS]
    jnz C151
; case 152
    mov word [CUR], T + 9728
    mov byte [PASS], 2
C152:
    call setup
    nop
    jmp short $+2
    times 2 nop
    shrd eax, esi, 29
    nop
    jmp short $+2
    times 2 nop
    daa
    nop
    jmp short $+2
    times 2 nop
    or bp, [bx+di]
    nop
    jmp short $+2
    times 2 nop
    adc esi, ebp
    nop
    jmp short $+2
    times 2 nop
    sbb ebp, ebp
    nop
    jmp short $+2
    times 2 nop
    not dh
    nop
    jmp short $+2
    times 2 nop
    mul dx
    nop
    jmp short $+2
    times 2 nop
    aam 92
    nop
    jmp short $+2
    times 2 nop
    rol ah, cl
    nop
    jmp short $+2
    times 2 nop
    cmpxchg ah, cl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    shrd eax, esi, 29
    daa
    or bp, [bx+di]
    adc esi, ebp
    sbb ebp, ebp
    not dh
    mul dx
    aam 92
    rol ah, cl
    cmpxchg ah, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    shrd eax, esi, 29
    nop
    daa
    or bp, [bx+di]
    nop
    adc esi, ebp
    sbb ebp, ebp
    nop
    not dh
    mul dx
    nop
    aam 92
    rol ah, cl
    nop
    cmpxchg ah, cl
    call save1
    align 16, nop
    times 13 nop
    call setup
    shrd eax, esi, 29
    daa
    nop
    or bp, [bx+di]
    adc esi, ebp
    nop
    sbb ebp, ebp
    not dh
    nop
    mul dx
    aam 92
    nop
    rol ah, cl
    cmpxchg ah, cl
    nop
    call save1
    dec byte [PASS]
    jnz C152
; case 153
    mov word [CUR], T + 9792
    mov byte [PASS], 2
C153:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov [bp+di+0xb5ff], di
    nop
    jmp short $+2
    times 2 nop
    dec si
    nop
    jmp short $+2
    times 2 nop
    btr si, si
    nop
    jmp short $+2
    times 2 nop
    mov byte [si], 0xfb
    nop
    jmp short $+2
    times 2 nop
    sbb si, si
    nop
    jmp short $+2
    times 2 nop
    mov ebp, [bx+si-76]
    nop
    jmp short $+2
    times 2 nop
    imul ecx, ebp
    nop
    jmp short $+2
    times 2 nop
    sbb cx, cx
    nop
    jmp short $+2
    times 2 nop
    mov cx, [0xe8ba]
    nop
    jmp short $+2
    times 2 nop
    not ecx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov [bp+di+0xb5ff], di
    dec si
    btr si, si
    mov byte [si], 0xfb
    sbb si, si
    mov ebp, [bx+si-76]
    imul ecx, ebp
    sbb cx, cx
    mov cx, [0xe8ba]
    not ecx
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [bp+di+0xb5ff], di
    nop
    dec si
    btr si, si
    nop
    mov byte [si], 0xfb
    sbb si, si
    nop
    mov ebp, [bx+si-76]
    imul ecx, ebp
    nop
    sbb cx, cx
    mov cx, [0xe8ba]
    nop
    not ecx
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [bp+di+0xb5ff], di
    dec si
    nop
    btr si, si
    mov byte [si], 0xfb
    nop
    sbb si, si
    mov ebp, [bx+si-76]
    nop
    imul ecx, ebp
    sbb cx, cx
    nop
    mov cx, [0xe8ba]
    not ecx
    nop
    call save1
    dec byte [PASS]
    jnz C153
; case 154
    mov word [CUR], T + 9856
    mov byte [PASS], 2
C154:
    call setup
    nop
    jmp short $+2
    times 2 nop
    dec eax
    nop
    jmp short $+2
    times 2 nop
    rol dword [bx+si], 3
    nop
    jmp short $+2
    times 2 nop
    mov eax, eax
    nop
    jmp short $+2
    times 2 nop
    and eax, 0x848e0d1d
    nop
    jmp short $+2
    times 2 nop
    movsb
    nop
    jmp short $+2
    times 2 nop
    lahf
    nop
    jmp short $+2
    times 2 nop
    mov al, al
    nop
    jmp short $+2
    times 2 nop
    and ecx, eax
    nop
    jmp short $+2
    times 2 nop
    dec al
    nop
    jmp short $+2
    times 2 nop
    sar ecx, 1
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    dec eax
    rol dword [bx+si], 3
    mov eax, eax
    and eax, 0x848e0d1d
    movsb
    lahf
    mov al, al
    and ecx, eax
    dec al
    sar ecx, 1
    call save1
    align 16, nop
    times 13 nop
    call setup
    dec eax
    nop
    rol dword [bx+si], 3
    mov eax, eax
    nop
    and eax, 0x848e0d1d
    movsb
    nop
    lahf
    mov al, al
    nop
    and ecx, eax
    dec al
    nop
    sar ecx, 1
    call save1
    align 16, nop
    times 13 nop
    call setup
    dec eax
    rol dword [bx+si], 3
    nop
    mov eax, eax
    and eax, 0x848e0d1d
    nop
    movsb
    lahf
    nop
    mov al, al
    and ecx, eax
    nop
    dec al
    sar ecx, 1
    nop
    call save1
    dec byte [PASS]
    jnz C154
; case 155
    mov word [CUR], T + 9920
    mov byte [PASS], 2
C155:
    call setup
    nop
    jmp short $+2
    times 2 nop
    add dword [0x8f74], 0x18
    nop
    jmp short $+2
    times 2 nop
    movzx esi, dh
    nop
    jmp short $+2
    times 2 nop
    bsr ecx, esi
    nop
    jmp short $+2
    times 2 nop
    mov ecx, 0xba2c5faf
    nop
    jmp short $+2
    times 2 nop
    shr cl, 1
    nop
    jmp short $+2
    times 2 nop
    xchg cl, dh
    nop
    jmp short $+2
    times 2 nop
    push cx
    nop
    jmp short $+2
    times 2 nop
    cmpxchg ecx, eax
    nop
    jmp short $+2
    times 2 nop
    movsx ebx, byte [0x12be]
    nop
    jmp short $+2
    times 2 nop
    rol bx, 3
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    add dword [0x8f74], 0x18
    movzx esi, dh
    bsr ecx, esi
    mov ecx, 0xba2c5faf
    shr cl, 1
    xchg cl, dh
    push cx
    cmpxchg ecx, eax
    movsx ebx, byte [0x12be]
    rol bx, 3
    call save1
    align 16, nop
    times 13 nop
    call setup
    add dword [0x8f74], 0x18
    nop
    movzx esi, dh
    bsr ecx, esi
    nop
    mov ecx, 0xba2c5faf
    shr cl, 1
    nop
    xchg cl, dh
    push cx
    nop
    cmpxchg ecx, eax
    movsx ebx, byte [0x12be]
    nop
    rol bx, 3
    call save1
    align 16, nop
    times 13 nop
    call setup
    add dword [0x8f74], 0x18
    movzx esi, dh
    nop
    bsr ecx, esi
    mov ecx, 0xba2c5faf
    nop
    shr cl, 1
    xchg cl, dh
    nop
    push cx
    cmpxchg ecx, eax
    nop
    movsx ebx, byte [0x12be]
    rol bx, 3
    nop
    call save1
    dec byte [PASS]
    jnz C155
; case 156
    mov word [CUR], T + 9984
    mov byte [PASS], 2
C156:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov byte [0x8444], 0x68
    nop
    jmp short $+2
    times 2 nop
    xlatb
    nop
    jmp short $+2
    times 2 nop
    not bp
    nop
    jmp short $+2
    times 2 nop
    push bp
    nop
    jmp short $+2
    times 2 nop
    bts ebp, ebp
    nop
    jmp short $+2
    times 2 nop
    mov dh, 0x9f
    nop
    jmp short $+2
    times 2 nop
    shr al, cl
    nop
    jmp short $+2
    times 2 nop
    rol al, 1
    nop
    jmp short $+2
    times 2 nop
    sbb dh, dh
    nop
    jmp short $+2
    times 2 nop
    sbb dx, dx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov byte [0x8444], 0x68
    xlatb
    not bp
    push bp
    bts ebp, ebp
    mov dh, 0x9f
    shr al, cl
    rol al, 1
    sbb dh, dh
    sbb dx, dx
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov byte [0x8444], 0x68
    nop
    xlatb
    not bp
    nop
    push bp
    bts ebp, ebp
    nop
    mov dh, 0x9f
    shr al, cl
    nop
    rol al, 1
    sbb dh, dh
    nop
    sbb dx, dx
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov byte [0x8444], 0x68
    xlatb
    nop
    not bp
    push bp
    nop
    bts ebp, ebp
    mov dh, 0x9f
    nop
    shr al, cl
    rol al, 1
    nop
    sbb dh, dh
    sbb dx, dx
    nop
    call save1
    dec byte [PASS]
    jnz C156
; case 157
    mov word [CUR], T + 10048
    mov byte [PASS], 2
C157:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov [0x24f8], edi
    nop
    jmp short $+2
    times 2 nop
    movsx eax, byte [0xa892]
    nop
    jmp short $+2
    times 2 nop
    mov [0x4e6c], al
    nop
    jmp short $+2
    times 2 nop
    mov ax, 0x585b
    nop
    jmp short $+2
    times 2 nop
    setnc ah
    nop
    jmp short $+2
    times 2 nop
    sahf
    nop
    jmp short $+2
    times 2 nop
    adc eax, eax
    nop
    jmp short $+2
    times 2 nop
    cmpxchg al, cl
    nop
    jmp short $+2
    times 2 nop
    sub ax, ax
    nop
    jmp short $+2
    times 2 nop
    adc al, 0x1
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov [0x24f8], edi
    movsx eax, byte [0xa892]
    mov [0x4e6c], al
    mov ax, 0x585b
    setnc ah
    sahf
    adc eax, eax
    cmpxchg al, cl
    sub ax, ax
    adc al, 0x1
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [0x24f8], edi
    nop
    movsx eax, byte [0xa892]
    mov [0x4e6c], al
    nop
    mov ax, 0x585b
    setnc ah
    nop
    sahf
    adc eax, eax
    nop
    cmpxchg al, cl
    sub ax, ax
    nop
    adc al, 0x1
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov [0x24f8], edi
    movsx eax, byte [0xa892]
    nop
    mov [0x4e6c], al
    mov ax, 0x585b
    nop
    setnc ah
    sahf
    nop
    adc eax, eax
    cmpxchg al, cl
    nop
    sub ax, ax
    adc al, 0x1
    nop
    call save1
    dec byte [PASS]
    jnz C157
; case 158
    mov word [CUR], T + 10112
    mov byte [PASS], 2
C158:
    call setup
    nop
    jmp short $+2
    times 2 nop
    not si
    nop
    jmp short $+2
    times 2 nop
    rol dl, 2
    nop
    jmp short $+2
    times 2 nop
    movsd
    nop
    jmp short $+2
    times 2 nop
    imul esi
    nop
    jmp short $+2
    times 2 nop
    shl eax, cl
    nop
    jmp short $+2
    times 2 nop
    movzx ebp, al
    nop
    jmp short $+2
    times 2 nop
    xlatb
    nop
    jmp short $+2
    times 2 nop
    shr al, 2
    nop
    jmp short $+2
    times 2 nop
    lodsd
    nop
    jmp short $+2
    times 2 nop
    sbb ah, ah
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    not si
    rol dl, 2
    movsd
    imul esi
    shl eax, cl
    movzx ebp, al
    xlatb
    shr al, 2
    lodsd
    sbb ah, ah
    call save1
    align 16, nop
    times 13 nop
    call setup
    not si
    nop
    rol dl, 2
    movsd
    nop
    imul esi
    shl eax, cl
    nop
    movzx ebp, al
    xlatb
    nop
    shr al, 2
    lodsd
    nop
    sbb ah, ah
    call save1
    align 16, nop
    times 13 nop
    call setup
    not si
    rol dl, 2
    nop
    movsd
    imul esi
    nop
    shl eax, cl
    movzx ebp, al
    nop
    xlatb
    shr al, 2
    nop
    lodsd
    sbb ah, ah
    nop
    call save1
    dec byte [PASS]
    jnz C158
; case 159
    mov word [CUR], T + 10176
    mov byte [PASS], 2
C159:
    call setup
    nop
    jmp short $+2
    times 2 nop
    rcl ax, cl
    nop
    jmp short $+2
    times 2 nop
    stosb
    nop
    jmp short $+2
    times 2 nop
    mov bl, [bp+di]
    nop
    jmp short $+2
    times 2 nop
    mov dx, [bx+36]
    nop
    jmp short $+2
    times 2 nop
    neg dh
    nop
    jmp short $+2
    times 2 nop
    not dl
    nop
    jmp short $+2
    times 2 nop
    xchg dx, si
    nop
    jmp short $+2
    times 2 nop
    inc dh
    nop
    jmp short $+2
    times 2 nop
    xadd edx, edx
    nop
    jmp short $+2
    times 2 nop
    mov [0x170c], edx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    rcl ax, cl
    stosb
    mov bl, [bp+di]
    mov dx, [bx+36]
    neg dh
    not dl
    xchg dx, si
    inc dh
    xadd edx, edx
    mov [0x170c], edx
    call save1
    align 16, nop
    times 13 nop
    call setup
    rcl ax, cl
    nop
    stosb
    mov bl, [bp+di]
    nop
    mov dx, [bx+36]
    neg dh
    nop
    not dl
    xchg dx, si
    nop
    inc dh
    xadd edx, edx
    nop
    mov [0x170c], edx
    call save1
    align 16, nop
    times 13 nop
    call setup
    rcl ax, cl
    stosb
    nop
    mov bl, [bp+di]
    mov dx, [bx+36]
    nop
    neg dh
    not dl
    nop
    xchg dx, si
    inc dh
    nop
    xadd edx, edx
    mov [0x170c], edx
    nop
    call save1
    dec byte [PASS]
    jnz C159
; case 160
    mov word [CUR], T + 10240
    mov byte [PASS], 2
C160:
    call setup
    nop
    jmp short $+2
    times 2 nop
    inc bx
    nop
    jmp short $+2
    times 2 nop
    xadd ecx, esi
    nop
    jmp short $+2
    times 2 nop
    mov bl, [si]
    nop
    jmp short $+2
    times 2 nop
    mov bp, [bx+di]
    nop
    jmp short $+2
    times 2 nop
    sbb bh, bh
    nop
    jmp short $+2
    times 2 nop
    adc [bx+0x8164], ebx
    nop
    jmp short $+2
    times 2 nop
    rcr bx, 1
    nop
    jmp short $+2
    times 2 nop
    xadd dh, bh
    nop
    jmp short $+2
    times 2 nop
    bts dx, dx
    nop
    jmp short $+2
    times 2 nop
    imul dx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    inc bx
    xadd ecx, esi
    mov bl, [si]
    mov bp, [bx+di]
    sbb bh, bh
    adc [bx+0x8164], ebx
    rcr bx, 1
    xadd dh, bh
    bts dx, dx
    imul dx
    call save1
    align 16, nop
    times 13 nop
    call setup
    inc bx
    nop
    xadd ecx, esi
    mov bl, [si]
    nop
    mov bp, [bx+di]
    sbb bh, bh
    nop
    adc [bx+0x8164], ebx
    rcr bx, 1
    nop
    xadd dh, bh
    bts dx, dx
    nop
    imul dx
    call save1
    align 16, nop
    times 13 nop
    call setup
    inc bx
    xadd ecx, esi
    nop
    mov bl, [si]
    mov bp, [bx+di]
    nop
    sbb bh, bh
    adc [bx+0x8164], ebx
    nop
    rcr bx, 1
    xadd dh, bh
    nop
    bts dx, dx
    imul dx
    nop
    call save1
    dec byte [PASS]
    jnz C160
; case 161
    mov word [CUR], T + 10304
    mov byte [PASS], 2
C161:
    call setup
    nop
    jmp short $+2
    times 2 nop
    adc dl, al
    nop
    jmp short $+2
    times 2 nop
    mov cl, dl
    nop
    jmp short $+2
    times 2 nop
    shl edx, cl
    nop
    jmp short $+2
    times 2 nop
    setc dl
    nop
    jmp short $+2
    times 2 nop
    xadd si, ax
    nop
    jmp short $+2
    times 2 nop
    shr ax, cl
    nop
    jmp short $+2
    times 2 nop
    xor ah, 0xf
    nop
    jmp short $+2
    times 2 nop
    sbb ax, ax
    nop
    jmp short $+2
    times 2 nop
    aad
    nop
    jmp short $+2
    times 2 nop
    shrd ebp, eax, 21
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    adc dl, al
    mov cl, dl
    shl edx, cl
    setc dl
    xadd si, ax
    shr ax, cl
    xor ah, 0xf
    sbb ax, ax
    aad
    shrd ebp, eax, 21
    call save1
    align 16, nop
    times 13 nop
    call setup
    adc dl, al
    nop
    mov cl, dl
    shl edx, cl
    nop
    setc dl
    xadd si, ax
    nop
    shr ax, cl
    xor ah, 0xf
    nop
    sbb ax, ax
    aad
    nop
    shrd ebp, eax, 21
    call save1
    align 16, nop
    times 13 nop
    call setup
    adc dl, al
    mov cl, dl
    nop
    shl edx, cl
    setc dl
    nop
    xadd si, ax
    shr ax, cl
    nop
    xor ah, 0xf
    sbb ax, ax
    nop
    aad
    shrd ebp, eax, 21
    nop
    call save1
    dec byte [PASS]
    jnz C161
; case 162
    mov word [CUR], T + 10368
    mov byte [PASS], 2
C162:
    call setup
    nop
    jmp short $+2
    times 2 nop
    imul di, si
    nop
    jmp short $+2
    times 2 nop
    setnc ch
    nop
    jmp short $+2
    times 2 nop
    pop dx
    nop
    jmp short $+2
    times 2 nop
    stosb
    nop
    jmp short $+2
    times 2 nop
    shld edx, edi, 23
    nop
    jmp short $+2
    times 2 nop
    shl dl, cl
    nop
    jmp short $+2
    times 2 nop
    mov dl, dl
    nop
    jmp short $+2
    times 2 nop
    mov dl, bh
    nop
    jmp short $+2
    times 2 nop
    and edx, 0x1c
    nop
    jmp short $+2
    times 2 nop
    sbb dx, dx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    imul di, si
    setnc ch
    pop dx
    stosb
    shld edx, edi, 23
    shl dl, cl
    mov dl, dl
    mov dl, bh
    and edx, 0x1c
    sbb dx, dx
    call save1
    align 16, nop
    times 13 nop
    call setup
    imul di, si
    nop
    setnc ch
    pop dx
    nop
    stosb
    shld edx, edi, 23
    nop
    shl dl, cl
    mov dl, dl
    nop
    mov dl, bh
    and edx, 0x1c
    nop
    sbb dx, dx
    call save1
    align 16, nop
    times 13 nop
    call setup
    imul di, si
    setnc ch
    nop
    pop dx
    stosb
    nop
    shld edx, edi, 23
    shl dl, cl
    nop
    mov dl, dl
    mov dl, bh
    nop
    and edx, 0x1c
    sbb dx, dx
    nop
    call save1
    dec byte [PASS]
    jnz C162
; case 163
    mov word [CUR], T + 10432
    mov byte [PASS], 2
C163:
    call setup
    nop
    jmp short $+2
    times 2 nop
    cmp dl, ch
    nop
    jmp short $+2
    times 2 nop
    mov cl, dl
    nop
    jmp short $+2
    times 2 nop
    sbb ch, ch
    nop
    jmp short $+2
    times 2 nop
    shl ebx, cl
    nop
    jmp short $+2
    times 2 nop
    sbb [bx+di], ebp
    nop
    jmp short $+2
    times 2 nop
    bt ebx, ebx
    nop
    jmp short $+2
    times 2 nop
    xadd bl, bh
    nop
    jmp short $+2
    times 2 nop
    imul bl
    nop
    jmp short $+2
    times 2 nop
    mov bl, 0xa6
    nop
    jmp short $+2
    times 2 nop
    movzx cx, bl
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    cmp dl, ch
    mov cl, dl
    sbb ch, ch
    shl ebx, cl
    sbb [bx+di], ebp
    bt ebx, ebx
    xadd bl, bh
    imul bl
    mov bl, 0xa6
    movzx cx, bl
    call save1
    align 16, nop
    times 13 nop
    call setup
    cmp dl, ch
    nop
    mov cl, dl
    sbb ch, ch
    nop
    shl ebx, cl
    sbb [bx+di], ebp
    nop
    bt ebx, ebx
    xadd bl, bh
    nop
    imul bl
    mov bl, 0xa6
    nop
    movzx cx, bl
    call save1
    align 16, nop
    times 13 nop
    call setup
    cmp dl, ch
    mov cl, dl
    nop
    sbb ch, ch
    shl ebx, cl
    nop
    sbb [bx+di], ebp
    bt ebx, ebx
    nop
    xadd bl, bh
    imul bl
    nop
    mov bl, 0xa6
    movzx cx, bl
    nop
    call save1
    dec byte [PASS]
    jnz C163
; case 164
    mov word [CUR], T + 10496
    mov byte [PASS], 2
C164:
    call setup
    nop
    jmp short $+2
    times 2 nop
    adc ah, ah
    nop
    jmp short $+2
    times 2 nop
    mov [bp+di], cl
    nop
    jmp short $+2
    times 2 nop
    salc
    nop
    jmp short $+2
    times 2 nop
    movzx edx, byte [0x1e1b]
    nop
    jmp short $+2
    times 2 nop
    xchg edx, esi
    nop
    jmp short $+2
    times 2 nop
    inc dh
    nop
    jmp short $+2
    times 2 nop
    xchg edx, eax
    nop
    jmp short $+2
    times 2 nop
    dec dx
    nop
    jmp short $+2
    times 2 nop
    sar dh, 2
    nop
    jmp short $+2
    times 2 nop
    mov [bp+si+54], dx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    adc ah, ah
    mov [bp+di], cl
    salc
    movzx edx, byte [0x1e1b]
    xchg edx, esi
    inc dh
    xchg edx, eax
    dec dx
    sar dh, 2
    mov [bp+si+54], dx
    call save1
    align 16, nop
    times 13 nop
    call setup
    adc ah, ah
    nop
    mov [bp+di], cl
    salc
    nop
    movzx edx, byte [0x1e1b]
    xchg edx, esi
    nop
    inc dh
    xchg edx, eax
    nop
    dec dx
    sar dh, 2
    nop
    mov [bp+si+54], dx
    call save1
    align 16, nop
    times 13 nop
    call setup
    adc ah, ah
    mov [bp+di], cl
    nop
    salc
    movzx edx, byte [0x1e1b]
    nop
    xchg edx, esi
    inc dh
    nop
    xchg edx, eax
    dec dx
    nop
    sar dh, 2
    mov [bp+si+54], dx
    nop
    call save1
    dec byte [PASS]
    jnz C164
; case 165
    mov word [CUR], T + 10560
    mov byte [PASS], 2
C165:
    call setup
    nop
    jmp short $+2
    times 2 nop
    mov al, ch
    nop
    jmp short $+2
    times 2 nop
    not eax
    nop
    jmp short $+2
    times 2 nop
    dec ah
    nop
    jmp short $+2
    times 2 nop
    xadd cx, ax
    nop
    jmp short $+2
    times 2 nop
    xadd al, al
    nop
    jmp short $+2
    times 2 nop
    lahf
    nop
    jmp short $+2
    times 2 nop
    rcr eax, 3
    nop
    jmp short $+2
    times 2 nop
    movzx eax, word [0x1096]
    nop
    jmp short $+2
    times 2 nop
    lea bx, [0xeb47]
    nop
    jmp short $+2
    times 2 nop
    push bx
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    mov al, ch
    not eax
    dec ah
    xadd cx, ax
    xadd al, al
    lahf
    rcr eax, 3
    movzx eax, word [0x1096]
    lea bx, [0xeb47]
    push bx
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov al, ch
    nop
    not eax
    dec ah
    nop
    xadd cx, ax
    xadd al, al
    nop
    lahf
    rcr eax, 3
    nop
    movzx eax, word [0x1096]
    lea bx, [0xeb47]
    nop
    push bx
    call save1
    align 16, nop
    times 13 nop
    call setup
    mov al, ch
    not eax
    nop
    dec ah
    xadd cx, ax
    nop
    xadd al, al
    lahf
    nop
    rcr eax, 3
    movzx eax, word [0x1096]
    nop
    lea bx, [0xeb47]
    push bx
    nop
    call save1
    dec byte [PASS]
    jnz C165
; case 166
    mov word [CUR], T + 10624
    mov byte [PASS], 2
C166:
    call setup
    nop
    jmp short $+2
    times 2 nop
    not cl
    nop
    jmp short $+2
    times 2 nop
    and ecx, ebx
    nop
    jmp short $+2
    times 2 nop
    sbb eax, eax
    nop
    jmp short $+2
    times 2 nop
    neg al
    nop
    jmp short $+2
    times 2 nop
    mov dh, al
    nop
    jmp short $+2
    times 2 nop
    sbb cl, cl
    nop
    jmp short $+2
    times 2 nop
    mov dl, 0xf8
    nop
    jmp short $+2
    times 2 nop
    shl dl, 1
    nop
    jmp short $+2
    times 2 nop
    dec edx
    nop
    jmp short $+2
    times 2 nop
    movsd
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    not cl
    and ecx, ebx
    sbb eax, eax
    neg al
    mov dh, al
    sbb cl, cl
    mov dl, 0xf8
    shl dl, 1
    dec edx
    movsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    not cl
    nop
    and ecx, ebx
    sbb eax, eax
    nop
    neg al
    mov dh, al
    nop
    sbb cl, cl
    mov dl, 0xf8
    nop
    shl dl, 1
    dec edx
    nop
    movsd
    call save1
    align 16, nop
    times 13 nop
    call setup
    not cl
    and ecx, ebx
    nop
    sbb eax, eax
    neg al
    nop
    mov dh, al
    sbb cl, cl
    nop
    mov dl, 0xf8
    shl dl, 1
    nop
    dec edx
    movsd
    nop
    call save1
    dec byte [PASS]
    jnz C166
; case 167
    mov word [CUR], T + 10688
    mov byte [PASS], 2
C167:
    call setup
    nop
    jmp short $+2
    times 2 nop
    lahf
    nop
    jmp short $+2
    times 2 nop
    salc
    nop
    jmp short $+2
    times 2 nop
    sar ah, 1
    nop
    jmp short $+2
    times 2 nop
    bsf eax, eax
    nop
    jmp short $+2
    times 2 nop
    push ax
    nop
    jmp short $+2
    times 2 nop
    rol eax, 2
    nop
    jmp short $+2
    times 2 nop
    dec ah
    nop
    jmp short $+2
    times 2 nop
    imul ax, ax
    nop
    jmp short $+2
    times 2 nop
    setz al
    nop
    jmp short $+2
    times 2 nop
    sbb ah, ah
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    lahf
    salc
    sar ah, 1
    bsf eax, eax
    push ax
    rol eax, 2
    dec ah
    imul ax, ax
    setz al
    sbb ah, ah
    call save1
    align 16, nop
    times 13 nop
    call setup
    lahf
    nop
    salc
    sar ah, 1
    nop
    bsf eax, eax
    push ax
    nop
    rol eax, 2
    dec ah
    nop
    imul ax, ax
    setz al
    nop
    sbb ah, ah
    call save1
    align 16, nop
    times 13 nop
    call setup
    lahf
    salc
    nop
    sar ah, 1
    bsf eax, eax
    nop
    push ax
    rol eax, 2
    nop
    dec ah
    imul ax, ax
    nop
    setz al
    sbb ah, ah
    nop
    call save1
    dec byte [PASS]
    jnz C167
; case 168
    mov word [CUR], T + 10752
    mov byte [PASS], 2
C168:
    call setup
    nop
    jmp short $+2
    times 2 nop
    rol al, cl
    nop
    jmp short $+2
    times 2 nop
    aam
    nop
    jmp short $+2
    times 2 nop
    aam 97
    nop
    jmp short $+2
    times 2 nop
    mul ax
    nop
    jmp short $+2
    times 2 nop
    xlatb
    nop
    jmp short $+2
    times 2 nop
    jo short $+3
    inc bx
    nop
    jmp short $+2
    times 2 nop
    mov edx, ebx
    nop
    jmp short $+2
    times 2 nop
    or bh, dl
    nop
    jmp short $+2
    times 2 nop
    imul si, bx
    nop
    jmp short $+2
    times 2 nop
    shl bl, 23
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    rol al, cl
    aam
    aam 97
    mul ax
    xlatb
    jo short $+3
    inc bx
    mov edx, ebx
    or bh, dl
    imul si, bx
    shl bl, 23
    call save1
    align 16, nop
    times 13 nop
    call setup
    rol al, cl
    nop
    aam
    aam 97
    nop
    mul ax
    xlatb
    nop
    jo short $+3
    inc bx
    mov edx, ebx
    nop
    or bh, dl
    imul si, bx
    nop
    shl bl, 23
    call save1
    align 16, nop
    times 13 nop
    call setup
    rol al, cl
    aam
    nop
    aam 97
    mul ax
    nop
    xlatb
    jo short $+3
    inc bx
    nop
    mov edx, ebx
    or bh, dl
    nop
    imul si, bx
    shl bl, 23
    nop
    call save1
    dec byte [PASS]
    jnz C168
; case 169
    mov word [CUR], T + 10816
    mov byte [PASS], 2
C169:
    call setup
    nop
    jmp short $+2
    times 2 nop
    sbb [0x8e8e], dx
    nop
    jmp short $+2
    times 2 nop
    or [0x3612], bl
    nop
    jmp short $+2
    times 2 nop
    movzx bx, byte [0xed1]
    nop
    jmp short $+2
    times 2 nop
    bts ax, ax
    nop
    jmp short $+2
    times 2 nop
    xor bl, 0x53
    nop
    jmp short $+2
    times 2 nop
    xchg eax, edi
    nop
    jmp short $+2
    times 2 nop
    movzx esi, word [0xeee0]
    nop
    jmp short $+2
    times 2 nop
    aad
    nop
    jmp short $+2
    times 2 nop
    bswap eax
    nop
    jmp short $+2
    times 2 nop
    lea ax, [bp+di]
    nop
    jmp short $+2
    times 2 nop
    call save0
    align 16, nop
    times 13 nop
    call setup
    sbb [0x8e8e], dx
    or [0x3612], bl
    movzx bx, byte [0xed1]
    bts ax, ax
    xor bl, 0x53
    xchg eax, edi
    movzx esi, word [0xeee0]
    aad
    bswap eax
    lea ax, [bp+di]
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb [0x8e8e], dx
    nop
    or [0x3612], bl
    movzx bx, byte [0xed1]
    nop
    bts ax, ax
    xor bl, 0x53
    nop
    xchg eax, edi
    movzx esi, word [0xeee0]
    nop
    aad
    bswap eax
    nop
    lea ax, [bp+di]
    call save1
    align 16, nop
    times 13 nop
    call setup
    sbb [0x8e8e], dx
    or [0x3612], bl
    nop
    movzx bx, byte [0xed1]
    bts ax, ax
    nop
    xor bl, 0x53
    xchg eax, edi
    nop
    movzx esi, word [0xeee0]
    aad
    nop
    bswap eax
    lea ax, [bp+di]
    nop
    call save1
    dec byte [PASS]
    jnz C169

    mov eax, [SUM]
    out DATA_PORT, eax
    mov eax, 170
    out DATA_PORT, eax
    mov al, 0x01
    out STATUS_PORT, al
    hlt

; the case's registers and flags, the top of the stack
setup:
    pop word [RETA]
    mov sp, STK
    mov si, [CUR]
    mov eax, [cs:si + 28]
    mov [STK], eax
    mov ah, [cs:si + 32]
    sahf
    mov eax, [cs:si]
    mov ebx, [cs:si + 4]
    mov ecx, [cs:si + 8]
    mov edx, [cs:si + 12]
    mov edi, [cs:si + 20]
    mov ebp, [cs:si + 24]
    mov esi, [cs:si + 16]
    jmp word [RETA]

; what the case left: registers, flags, the stack, the memory (put back)
%macro LEFT 0
    mov [R1], eax
    mov [R1 + 4], ebx
    mov [R1 + 8], ecx
    mov [R1 + 12], edx
    mov [R1 + 16], esi
    mov [R1 + 20], edi
    mov [R1 + 24], ebp
    pushfd
    pop eax
    and eax, 0x8D5
    mov [R1 + 28], eax
    pop word [RETA]
    mov [R1 + 32], esp
    mov ebp, esp
    mov eax, [bp]
    mov [R1 + 36], eax
    mov si, [CUR]
%assign k 0
%rep 2
    mov di, [cs:si + 36 + k * 12]
    mov eax, [di]
    mov [R1 + 40 + k * 8], eax
    mov eax, [di + 4]
    mov [R1 + 44 + k * 8], eax
%assign k k + 1
%endrep
%assign k 0
%rep 2
    mov di, [cs:si + 36 + k * 12]
    mov eax, [cs:si + 40 + k * 12]
    mov [di], eax
    mov eax, [cs:si + 44 + k * 12]
    mov [di + 4], eax
%assign k k + 1
%endrep
%endmacro
save0:
    LEFT
    xor di, di
    mov edx, [SUM]
.n: mov eax, [R1 + di]
    mov [R0 + di], eax
    rol edx, 1
    add edx, eax
    add di, 4
    cmp di, 56
    jb .n
    mov [SUM], edx
    jmp word [RETA]
save1:
    LEFT
    xor di, di
.n: mov eax, [R1 + di]
    cmp eax, [R0 + di]
    jne fail
    add di, 4
    cmp di, 56
    jb .n
    jmp word [RETA]
fail:
    xor eax, eax
    mov ax, [CUR]
    sub ax, T
    shr eax, 6
    out DATA_PORT, eax
    xor eax, eax
    mov ax, di
    shr eax, 2
    out DATA_PORT, eax
    mov eax, [R0 + di]
    out DATA_PORT, eax
    mov eax, [R1 + di]
    out DATA_PORT, eax
    mov al, 0xF1
    out STATUS_PORT, al
    hlt

align 4, db 0
T:
    dd 0x50237068, 0xc4de335f, 0x8a0e7840, 0x9fb0c3fe, 0x2c0fd48a, 0x83377c0f, 0xf66c7bff, 0x1340, 0x46, 0x5088, 0x637ff608, 0xdc5ddccc, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x2bf356a5, 0x90c309d4, 0xbf632f0e, 0x3e535705, 0x2cf815fe, 0x420d018d, 0x1963aeec, 0x1378, 0x56, 0x1608, 0xb6310388, 0x2f0eea4c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x72b7d9d5, 0x511d78cd, 0x17a95cee, 0x159fbc84, 0x1a550be3, 0xe3a1581d, 0x48c388db, 0x22cc, 0x3, 0x72b0, 0x7a547bb0, 0xf3326274, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x3a3d3a42, 0xfeb047e2, 0x74af346f, 0x145079c6, 0xe5864358, 0xe8b65b1f, 0x55529363, 0x12b8, 0xd2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa0f4463f, 0x51642311, 0xecc9c13f, 0x5f95a767, 0x29502bd7, 0x903eab44, 0xc6827054, 0x2240, 0xc3, 0x1bf4, 0xa6b5a7b4, 0x1f938e78, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xd9ca73bf, 0x3df5982, 0xb2d44409, 0x9e8e1ce8, 0x70b89709, 0x3d3abeb9, 0x1abca51b, 0x11bc, 0x6, 0x9708, 0xaa833488, 0x23611b4c, 0xbeb8, 0xe430d538, 0x5d0ebbfc, 0x0
    dd 0x81f28377, 0xbdd1be43, 0xe17b4367, 0xd89a091d, 0xb3c54c13, 0x3183619, 0x53a615b7, 0x6634, 0xd3, 0xbe40, 0xba2fca40, 0x330db104, 0x8588, 0xdfb19b08, 0x588f81cc, 0x0
    dd 0x7125638b, 0xafc86995, 0x75a14f65, 0x2aa0371e, 0xd378bd64, 0xac17cf51, 0x79ae5f17, 0x3828, 0xd7, 0x898, 0xacbdc918, 0x259bafdc, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x70cad7c7, 0x1498613f, 0x119d4cb4, 0x885c91ee, 0xd25229b8, 0xcd0087bb, 0xda47d6f2, 0x37a4, 0xc2, 0x9298, 0x94573318, 0xd3519dc, 0x87b8, 0xf90bce38, 0x71e9b4fc, 0x0
    dd 0xc53aae77, 0x481b4c02, 0x2dec204b, 0xcc80b9ef, 0x78bc412e, 0x4e3d1345, 0xed1d1d26, 0x4de4, 0x93, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb3a1a49f, 0x243d42b2, 0x85e476de, 0x301a3c7c, 0xac4274a7, 0xa3bc5a64, 0x85a7227e, 0x4d24, 0x16, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x2945365d, 0x42239b65, 0x7e915d3d, 0xce84d00a, 0x32987afb, 0x10af6b83, 0x87ce3344, 0x3644, 0xc6, 0x6b80, 0x4b99d380, 0xc477ba44, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x7bc8a3b3, 0x88eb0d52, 0x12b7242f, 0x29a4657b, 0x1ae74fca, 0x61e68224, 0x50221a59, 0x104c, 0x2, 0x9c7c, 0x7106cdbc, 0xe9e4b480, 0x8224, 0x6b98fee4, 0xe476e5a8, 0x0
    dd 0x1136ce26, 0xc1862640, 0x25fd4689, 0xe019c2d6, 0x1fb7d8cd, 0x6a28ca92, 0x19d9210a, 0x68a4, 0x6, 0x9fd8, 0xf3639c58, 0x6c41831c, 0x14d0, 0xe294b3d0, 0x5b729a94, 0x0
    dd 0x586db8dd, 0x1528c1a2, 0x293885ee, 0xc31ad786, 0x9de471ee, 0xcaea3948, 0xae757628, 0x7d04, 0x96, 0xaa38, 0x72f228b8, 0xebd00f7c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x5b1d76d9, 0x1f3e53a1, 0x75b03c64, 0x8a397f0e, 0xc9314f33, 0x7f6c3224, 0xe3f864b9, 0x592c, 0x12, 0x9004, 0xad5176c4, 0x262f5d88, 0x199c, 0xd4b070dc, 0x4d8e57a0, 0x0
    dd 0x2203b539, 0x4630a589, 0x79e079b9, 0xc60954d2, 0xfbc939e, 0xd294c0d0, 0x974e7791, 0x4630, 0xc6, 0xc0d0, 0x28579fd0, 0xa1358694, 0xc08c, 0x219b4ccc, 0x9a793390, 0x0
    dd 0x12cdda15, 0xb1330cc4, 0x65645cd3, 0x6bc3b793, 0x7bae5fd7, 0xdba3ca9c, 0x27c82ded, 0x4c5c, 0xc3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xf974aa72, 0xffe23302, 0x5146d1e3, 0xdc9d3898, 0x23e08ca, 0x6eb9cc9d, 0xad506745, 0x5d84, 0xc2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x33f7902, 0xa154c128, 0x9e51fb1, 0x977e852e, 0x744b7710, 0x4f6a85e, 0xcc8b0bb4, 0x1f4c, 0x52, 0x1a9c, 0xc2a21dc, 0x850808a0, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xca7faa95, 0xb5aa2653, 0xa6cb5bf6, 0xe2f5d778, 0x8db8cd1f, 0x8720d130, 0x305ea12e, 0x13fc, 0x3, 0xd130, 0xf4c05230, 0x6d9e38f4, 0xd670, 0x97ff3370, 0x10dd1a34, 0x0
    dd 0x4b764f1f, 0xd4f2d4c3, 0xd27cc25e, 0x3eab5135, 0x90c1d26a, 0x3f8ac420, 0x75ffdaa2, 0x7dd0, 0x52, 0xc3f4, 0xe91cfb4, 0x876fb678, 0xc420, 0x401aba20, 0xb8f8a0e4, 0x0
    dd 0x27c5973a, 0x95d8085f, 0x1926b966, 0xa107d4e4, 0x35785e29, 0xad587b96, 0x530e1f5d, 0x534c, 0x16, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xee200744, 0x9ab10f, 0xa441c113, 0x538e3269, 0x107a4b8a, 0xc9a8765d, 0xec3c9479, 0x7db4, 0x17, 0xb10c, 0xc5bd154c, 0x3e9afc10, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x445aa139, 0xb1bf107c, 0x7720b9b9, 0xa5579698, 0xb5133f, 0x3fb250a6, 0x73b863c5, 0x7290, 0x53, 0x8d14, 0xea5bfed4, 0x6339e598, 0x6fbc, 0x3e811cfc, 0xb75f03c0, 0x0
    dd 0xc70a5303, 0x6f32a4d9, 0xcc5fc259, 0x3307ae6e, 0xe7871fb3, 0xeed75c60, 0xb4dc33c1, 0x4448, 0x2, 0x5c60, 0x44893e60, 0xbd672524, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xebc8204f, 0x1ee5a128, 0xa06e4ce0, 0xeaa632fd, 0x94abb908, 0xc9ce872c, 0x26ecd2e8, 0x7340, 0xc3, 0x5a14, 0xdd1dbbd4, 0x55fba298, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xcb46ccc1, 0x77944437, 0xc7a59bcf, 0xfcb0d780, 0x8a0549d3, 0x76a67e92, 0x2ecc89bb, 0x2084, 0xc2, 0x15b0, 0x531f2eb0, 0xcbfd1574, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x1d2c31a, 0xcdf44b8f, 0x4cc2aa1d, 0x294ec6e7, 0xcfa1be83, 0x8594b3a5, 0x3c57cb7e, 0x8ac, 0x97, 0xa10, 0xe388510, 0x87166bd4, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x26748ddd, 0xa798c815, 0xea1b8c47, 0x3120b9f5, 0xa2e96a62, 0x885cd346, 0x9571ba5e, 0x70e0, 0x6, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x7769d6e1, 0x793378b7, 0xc32e76d4, 0xeac3b56, 0xff07b07e, 0x6cdc8dd6, 0x9149db02, 0x4014, 0x42, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xd8568041, 0xd64c2ed2, 0x4dc06d65, 0xb87d78c0, 0x6750cff8, 0xbc2a83a, 0x73f97d63, 0x2fd4, 0x17, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa45d05aa, 0x82ccce12, 0x900a6afd, 0x6ca9ccdd, 0xa7512537, 0x7f639df1, 0xc1408fa2, 0x3670, 0x83, 0x9df0, 0x59a3a2f0, 0xd28189b4, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x41c88e9e, 0xa6330aa6, 0xf3ff63a5, 0x975b261, 0x36757b43, 0xb24f1721, 0x5f428d7c, 0x6bb8, 0x42, 0x1720, 0xc2de1d20, 0x3bbc03e4, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x67155b8e, 0xffc27ffa, 0x5ac65f61, 0x905e41b0, 0x4ae53dd5, 0x22536f01, 0xd32e9b7d, 0x2398, 0xd3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x28097fd5, 0x51c32a52, 0x9a294a7d, 0x76b18d33, 0x8af5c388, 0x152692b7, 0x4003019b, 0x6624, 0xc3, 0xc520, 0x77946b20, 0xf07251e4, 0x2804, 0x23e18ec4, 0x9cbf7588, 0x0
    dd 0xcf6e2b1a, 0xc940184e, 0x2fd99e6f, 0x635edc1d, 0x5650a586, 0xf0a1b529, 0x401b11e7, 0x47b4, 0x96, 0x5f38, 0x324b4db8, 0xab29347c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xc8676495, 0xa2f53b2c, 0xfdea9835, 0x961390e7, 0xeadab993, 0x8608d827, 0x468f89ad, 0x4b18, 0x17, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa28591fb, 0xd7ea459b, 0x7eca7750, 0x562ad780, 0x2a905af9, 0xca9693b9, 0x71c0908e, 0x42f0, 0x86, 0x2444, 0xd3d93704, 0x4cb71dc8, 0x4598, 0xe4bcf618, 0x5d9adcdc, 0x0
    dd 0xe97fdb8b, 0x6f460f31, 0xd20935e5, 0x5607bfbd, 0x87c4ce67, 0xfc11d985, 0xedb50ed6, 0x7c8, 0x42, 0xd984, 0x9ac1c844, 0x139faf08, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x5d934292, 0xfa2d7b41, 0xa064089a, 0x3378dbdc, 0xaeeb98e3, 0xb2b2da9e, 0x5c8bb3a0, 0x645c, 0x56, 0x41bc, 0x46a34efc, 0xbf8135c0, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xdaf0c19b, 0x7b11227c, 0xdf74767b, 0x49305a97, 0x90c6403d, 0xada18a4d, 0xd2b1d130, 0x7e1c, 0xd6, 0x9e20, 0x40a7420, 0x7ce85ae4, 0x3264, 0xa3701b24, 0x1c4e01e8, 0x0
    dd 0xddc69ea1, 0xd01a39c9, 0x37d30f4e, 0xe964d9f8, 0xc8b6891d, 0x5263aba7, 0x26241d0e, 0x2564, 0xd7, 0xc164, 0xa069fa24, 0x1947e0e8, 0xaba4, 0x69d33064, 0xe2b11728, 0x0
    dd 0xf5a93414, 0x8934bb55, 0xf1d719a6, 0x86e53bf0, 0x41804d4c, 0x34db19a1, 0x604aafef, 0x66fc, 0x52, 0x2498, 0xbe0d2518, 0x36eb0bdc, 0x1050, 0xe8f11750, 0x61cefe14, 0x0
    dd 0x9a35940, 0xd6561e23, 0x95629872, 0xe59633bd, 0xd40b777b, 0x87eb819b, 0xd6329aef, 0x4fb0, 0x6, 0xc770, 0x57ddd470, 0xd0bbbb34, 0x2e20, 0xbecd0420, 0x37aaeae4, 0x0
    dd 0x3b0d7cba, 0xf42113a3, 0xa4d94b68, 0xb97cc151, 0xea725a68, 0x795fce50, 0xd5d283c, 0x49f4, 0xd7, 0x13a0, 0xb431a0, 0x79921864, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xaea05ad2, 0x49ce2176, 0x567fafcd, 0xf1142a35, 0x610456f7, 0xce352ec4, 0x7ae577ee, 0x7780, 0x96, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa1602230, 0x44f43547, 0xc4807d39, 0x38c4067b, 0xaacd02ea, 0x4714c4a0, 0x37885d7d, 0x4778, 0xc6, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x93d23a24, 0x2d4271ba, 0x48a9cea2, 0xea5134e3, 0x266a0c83, 0x5a3757b1, 0x928e9d88, 0x2f54, 0x12, 0x7ffc, 0x43fa993c, 0xbcd88000, 0xa5bc, 0xf22c72fc, 0x6b0a59c0, 0x0
    dd 0x79ce7bd9, 0x2b5972e, 0xf32a7aff, 0xa794a93, 0xe4f2c98e, 0x195fc727, 0x6cbbaf5b, 0x3528, 0x2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xbf189b55, 0xba9aa7a1, 0x9d988430, 0x7e5cde96, 0x98b3ca01, 0x7c442464, 0x83bc6c04, 0xb94, 0x6, 0x3a14, 0xede79bd4, 0x66c58298, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x8a7f365a, 0x1bdc654a, 0x799e7216, 0x684106af, 0xf977dcaa, 0xab219f0a, 0x66085f6c, 0x16a4, 0x87, 0xcb58, 0x60912fd8, 0xd96f169c, 0x4a6c, 0xc89480ac, 0x41726770, 0x0
    dd 0xd5695177, 0x75d3260a, 0x3e6e030d, 0xe454db9c, 0xb2d404da, 0x581b3d08, 0x3b0b7ca8, 0x6c00, 0xc7, 0x3d08, 0x29bafa88, 0xa298e14c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x17803b59, 0xf56668ab, 0xe4169133, 0x3daa8270, 0x66558d5a, 0x8e1c6f0f, 0x36cc5534, 0x46dc, 0x87, 0xc938, 0x2aae97b8, 0xa38c7e7c, 0x68a8, 0x5dd7c428, 0xd6b5aaec, 0x0
    dd 0xd46b6db6, 0xdccf4756, 0x435a6b0c, 0xf7965b4a, 0x300a1800, 0x6529f0e, 0xc8ec1bfd, 0x4f9c, 0xd6, 0x9f0c, 0xdf2ea34c, 0x580c8a10, 0x5bd8, 0x37109858, 0xafee7f1c, 0x0
    dd 0x59678049, 0x5822da6f, 0x328fc7e8, 0xf5d5b1e1, 0xa14cbf91, 0xd5b1ae19, 0x4a88ce16, 0x7818, 0x42, 0x5390, 0xfba8d690, 0x7486bd54, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xc54713f5, 0x39c169d6, 0xb57324e7, 0x4e57c284, 0xc04b0cda, 0x197c0a5c, 0xee81354, 0x73e4, 0xd6, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x76305c4c, 0xb5c90aee, 0x479f96ba, 0xac7da355, 0xaeaa9ad1, 0xe6f13423, 0x60dcc838, 0x6d64, 0x97, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x33856d78, 0xd698810b, 0x74a06c3b, 0x4d3ca66d, 0x73277cc0, 0x3d5e7add, 0xd4fd8dca, 0x3d08, 0x16, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x915777be, 0x22dca0ac, 0xd0afad28, 0x85687c6a, 0x10c82b31, 0x8961abd9, 0xbba28c31, 0x5d94, 0x47, 0x7eb0, 0x1408c7b0, 0x8ce6ae74, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x639cb376, 0xb205b125, 0x333287c0, 0xd7fd6c42, 0xd09d904, 0xf9618db8, 0x5ac9562d, 0x7e64, 0x2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x7823c3e6, 0x40a0c0e6, 0x89771289, 0x4f0ec204, 0xdfb796ca, 0x8865526a, 0x8851a0d8, 0x597c, 0x92, 0x66f4, 0xe75c82b4, 0x603a6978, 0x5268, 0xb8421e8, 0x846208ac, 0x0
    dd 0x7614b9d9, 0xd9a78753, 0x833fad67, 0xba0ade79, 0x864d1b5, 0x20a60db4, 0x63fa5fa1, 0x3478, 0x3, 0x3478, 0x6eb8fef8, 0xe796e5bc, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x1b2cd797, 0x2c845590, 0xece9cd0f, 0x4c96991d, 0xd4207290, 0xb794a551, 0xf6b760d4, 0x7ab8, 0x56, 0x1de8, 0xab0f5568, 0x23ed3c2c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xc15d2c8f, 0xe1190900, 0x680d6ac, 0x6bc3bf86, 0x54946d1c, 0x74bdd7e8, 0x9a2c399e, 0xf38, 0x93, 0xd2d0, 0xee611d0, 0x87c3f894, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x1565c1e6, 0xcc41afec, 0xab5dcbac, 0x6fe4cf35, 0x290984fa, 0x41f2da5b, 0xd58aa7dd, 0x3b0c, 0x82, 0xa83c, 0x7cdcad7c, 0xf5ba9440, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x3133043a, 0x445ecd55, 0x2ca418a1, 0xe6c32121, 0xe05b3239, 0x38ac484c, 0xa24448ed, 0x6acc, 0x86, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xdbf369e0, 0x9a2ddc4c, 0x65880c84, 0x356275b6, 0x635eca20, 0x57bc2b46, 0xbe859d3c, 0x693c, 0xc2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x3a2ed8, 0x17517e34, 0x461728bf, 0x64c615a3, 0x7b5d29aa, 0x47b6a1ee, 0xb49a7890, 0x4bb8, 0xd3, 0xa238, 0xb724a0b8, 0x3002877c, 0x4bb8, 0xf8865238, 0x716438fc, 0x0
    dd 0xd6710e69, 0x52369b50, 0x7119cfa7, 0xf93d605e, 0x6d63081b, 0x68c566f4, 0x16f9356a, 0x64f4, 0x86, 0x6f00, 0xdc3bf00, 0x86a1a5c4, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x400136f6, 0xc8899e7, 0x87851bd4, 0x5178cad0, 0x70a3b10e, 0x7a5b0248, 0xf6166bd8, 0x266c, 0x16, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x69db6094, 0x7fd17413, 0xcb37a75f, 0x2ca3c0c, 0x50e824f0, 0x85fade0e, 0x545bcda9, 0x3784, 0xd2, 0x5220, 0x8be9e820, 0x4c7cee4, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x62c1cc7b, 0x8f77c27f, 0xa40d3aee, 0x82f85b0f, 0x40b6de9, 0x5e684c52, 0xda730c82, 0x5ea8, 0xd2, 0x58d4, 0x17c59e94, 0x90a38558, 0xc27c, 0xad1713bc, 0x25f4fa80, 0x0
    dd 0x6a5a32b, 0x6322d7d7, 0x5aaa2131, 0xf9cc5d8a, 0x143c9776, 0x12e03182, 0xc1e0cc1b, 0x4630, 0x16, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa778dcd1, 0xd6137dfe, 0x825bd673, 0xc4428471, 0xcfac0daf, 0x616b8043, 0x23cf3a0d, 0x30f4, 0xd6, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x48a17dd0, 0xb7db366e, 0xe3692bd7, 0xaf5f03c2, 0x908e6d35, 0xd815dd5f, 0x3790169c, 0x1b0c, 0x47, 0x83d0, 0xf05872d0, 0x69365994, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x55ae270a, 0x1115203f, 0xf8b30eaa, 0x6ff5acec, 0xf39d647d, 0x74774e83, 0x60878e6b, 0x2e74, 0x57, 0x6440, 0x39679040, 0xb2457704, 0x4400, 0xbc530400, 0x3530eac4, 0x0
    dd 0x7639226e, 0x193bb643, 0x6ed76e75, 0x619dd3ac, 0xa67280c8, 0x6d7105e4, 0x5b308d79, 0x57f8, 0x93, 0x5e4, 0xfec8d6a4, 0x77a6bd68, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xfe267ed2, 0x4cc1d1b6, 0xe9441a55, 0x21bad966, 0x88010ae1, 0x74a2d4f5, 0x61a36238, 0x6750, 0x82, 0x267c, 0xdeef37bc, 0x57cd1e80, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x9e74355e, 0x10424b97, 0x98338c70, 0xa93c3825, 0xd5ea3855, 0x5b097345, 0xed29d579, 0x3200, 0x6, 0xbedc, 0x23fdf21c, 0x9cdbd8e0, 0x767c, 0x34f687bc, 0xadd46e80, 0x0
    dd 0x4165a4ed, 0xb3586d9c, 0x53dd9804, 0xbf3cd98e, 0xe3f49ddd, 0x4992a0eb, 0x477681c3, 0x2198, 0x2, 0x28c0, 0x549eecc0, 0xcd7cd384, 0x9804, 0x691efec4, 0xe1fce588, 0x0
    dd 0x2709a071, 0x14428b85, 0x4941be6c, 0x72c1148c, 0x3e7b699c, 0xf333a884, 0xb7756b00, 0x1764, 0x46, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x94992b86, 0xe8c7cb85, 0x8d90f76, 0x5aa9547c, 0x39a16601, 0xa3dcd5c3, 0x4f37131f, 0xe44, 0x46, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa0127d4c, 0x3aec2e63, 0x4c4593df, 0xe11079c1, 0x979b8c55, 0x53c2d7b6, 0x1eb1b4e0, 0x66f8, 0x3, 0x4134, 0x392aa8f4, 0xb2088fb8, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb5bc6456, 0x35c47e42, 0x8515bc5c, 0x719f1dbc, 0x260f2743, 0x572c2060, 0x8743b86d, 0xedc, 0xd6, 0x2060, 0x4403c260, 0xbce1a924, 0x2744, 0x7a464a04, 0xf32430c8, 0x0
    dd 0x7b68ca78, 0x57f118ed, 0xd5226a53, 0xb61b3ae3, 0x2ac08bf9, 0xdb130555, 0x25c59de, 0x414c, 0x2, 0xaa84, 0x6b6a4944, 0xe4483008, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xc5989134, 0x9c4bc8c4, 0x7231297f, 0xeb15539f, 0x2a278b68, 0x7192db03, 0xd28323fe, 0x7c78, 0xc3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa4c7d06b, 0x7337baf0, 0x8f6d0847, 0xef584fa2, 0xb9010a0, 0x38d00f1e, 0x804bbfc1, 0x35c, 0x56, 0x9924, 0x6787e5e4, 0xe065cca8, 0xb4d4, 0x7813a94, 0x805f2158, 0x0
    dd 0x23737c18, 0xb6720dca, 0x265b85c6, 0x557ed01b, 0x555e840b, 0x5bd5b78b, 0x514dd22e, 0x559c, 0x57, 0xb788, 0xb5762d08, 0x2e5413cc, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb56d9e4e, 0xe43ba866, 0xc5e40cb3, 0x5c94c290, 0x3429025d, 0x18e01187, 0x28434942, 0x1c90, 0x47, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x28982a0a, 0x4efbbf3c, 0x8bed137b, 0x2fb5bed8, 0x83a95933, 0xa2e247a9, 0xd0f2570d, 0x2e34, 0x93, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x966d1e09, 0x23c49f19, 0xd59d3436, 0x6a2cc985, 0x47950b0a, 0xca59ae4a, 0x91cf1675, 0xc2c, 0x83, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x4b14237e, 0xe84cc895, 0x7e10312e, 0x28bb79ea, 0x6786c52b, 0x2db8901e, 0x9ad31ffb, 0xdb0, 0x46, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x45a08b01, 0x5407ddbd, 0x214735fd, 0x8d3075d0, 0xaac51952, 0xb3c99b79, 0x8308a4b, 0x1604, 0x7, 0xbf14, 0xc02090d4, 0x38fe7798, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa5563f84, 0x1b37f1a, 0xac00e11, 0x5ce34d9d, 0x61aa3e70, 0xb30956eb, 0xf58abcda, 0x2990, 0x82, 0x13c4, 0x40814e84, 0xb95f3548, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x15748074, 0x94be7ba4, 0x7d69bb85, 0xee19b1b8, 0x463d15a1, 0x4e35cbdf, 0x273138b0, 0x52d0, 0xc2, 0xd1e4, 0x33c1e2a4, 0xac9fc968, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb120adc0, 0xf54a38d3, 0xa0cda41b, 0xf718add7, 0xdf9c4f14, 0x89eada1, 0x55db4a78, 0x3848, 0x42, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa9f85b86, 0x61199a45, 0x18206b17, 0xf3924e, 0x17cbc4ff, 0x94497d57, 0x6020ae83, 0x2dbc, 0x17, 0x3b00, 0xc90bcb00, 0x41e9b1c4, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb14f852a, 0x2058b60b, 0x45f60633, 0x128db17f, 0x74bd8e72, 0x6e41234c, 0x6c98a306, 0x2e98, 0x83, 0x234c, 0x8e1b538c, 0x6f93a50, 0x9b4, 0x3248c974, 0xab26b038, 0x0
    dd 0xb8527eff, 0xa02d3259, 0xd81a1067, 0xc87e64aa, 0x8d845ac3, 0xc39aa9f2, 0x888a19c0, 0x4968, 0x92, 0xce18, 0x791fd698, 0xf1fdbd5c, 0x8534, 0xf57dacf4, 0x6e5b93b8, 0x0
    dd 0x195bd343, 0xfeda16d1, 0x733389c5, 0x434ca39a, 0x62530dcd, 0xa6d55512, 0xda19d8b5, 0x5e18, 0xc2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xd6ddb526, 0x26ed9102, 0x860812fa, 0x7283255d, 0x2aecb7e9, 0x9b7b9d6a, 0x7e45953c, 0x4a78, 0x3, 0x9d68, 0x4c2afce8, 0xc508e3ac, 0xc1d0, 0x5fd150d0, 0xd8af3794, 0x0
    dd 0x3b72610c, 0xad691f77, 0x2025c34f, 0x5bb23feb, 0x2d1ca017, 0xa46273fc, 0x6ff4b8b8, 0x5390, 0xc2, 0x1eb4, 0xbf444e74, 0x38223538, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x2177c225, 0x8e72218, 0x4cbacebf, 0x4a7f4fa4, 0x65059c77, 0xc2dbc29b, 0x6f9db103, 0x1920, 0x2, 0xd57c, 0xcb1f36bc, 0x43fd1d80, 0x9cc4, 0xf0a10784, 0x697eee48, 0x0
    dd 0x3ca6ae4c, 0x3fc29e78, 0x3dae6b1d, 0x51f3a914, 0x136264d0, 0x39cc3bab, 0x107eb726, 0x5370, 0x93, 0x53dc, 0xf420f71c, 0x6cfedde0, 0x3ba8, 0x9d73a728, 0x16518dec, 0x0
    dd 0x400d9d28, 0x9d9f4753, 0x7cdb56f6, 0xd1fb6495, 0xa826341b, 0x8edfb047, 0x2dbe76e6, 0x181c, 0x3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x3dfa6d67, 0x8a3a6aff, 0xa79fbee7, 0xe7918c17, 0xa82f1811, 0x63ae97f5, 0x95a78c12, 0x7644, 0x3, 0x8c2c, 0x8815b66c, 0xf39d30, 0x6b18, 0x5106398, 0x7dee4a5c, 0x0
    dd 0xbcfd30e1, 0x14653d76, 0x80093c42, 0xdde1c169, 0xc4925215, 0xe9914f51, 0xfeab574f, 0x6dd0, 0x97, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x35fc59eb, 0x8da0c3f1, 0x263f9428, 0xad257213, 0xe2d9301c, 0x7c91cf94, 0x7ae2c54b, 0x7114, 0xc6, 0xc7b4, 0x5e9a2774, 0xd7780e38, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb20c9736, 0x44de42fc, 0x4e9b420a, 0x59a210c1, 0x71e15355, 0x9b8218ca, 0x9ac3b7d, 0x1444, 0xd2, 0x3bd0, 0x561eaad0, 0xcefc9194, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x8714a539, 0x9b0fc38d, 0xd7c60272, 0xb2343e62, 0x1f974ba8, 0x1e046551, 0x9e67b8ad, 0x3af8, 0xc6, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb41ebb51, 0xeebf82b6, 0xf29d27fd, 0xcea1b807, 0xb57cdc08, 0x7bdf83e8, 0x8282da02, 0x79b8, 0x42, 0x83e8, 0xc58bdb68, 0x3e69c22c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa22ea002, 0x84c569e3, 0x2057b406, 0x8955c63, 0xfe290a91, 0x8c691c50, 0x5c718559, 0x49ac, 0xd7, 0x8fe8, 0x5f402768, 0xd81e0e2c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x7c5705fc, 0x6f0ca815, 0xcda939f, 0xf5442eef, 0xe89136b, 0xd8c054d2, 0xc36da1ab, 0x655c, 0x13, 0x54d0, 0xc100f3d0, 0x39deda94, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb3f5c3a3, 0xe0946108, 0x33950505, 0xf9f57f17, 0xf9616f3f, 0xe6b246d7, 0x56fa515e, 0x3adc, 0x52, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x7cea4935, 0x833d7ba6, 0x71b62a39, 0xab438127, 0xd2c99d66, 0xc79b7c3e, 0x8afc4853, 0x520c, 0xc7, 0x7c4, 0xa6cd0284, 0x1faae948, 0x7c3c, 0xf3f2417c, 0x6cd02840, 0x0
    dd 0xbefccb43, 0x1af2301f, 0x12d45b83, 0xb79a010c, 0x42b4a086, 0x8c9ad3d0, 0x97878fb6, 0x767c, 0x47, 0x7078, 0x6f3e7af8, 0xe81c61bc, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xf7eaf44, 0x8d558412, 0xe2fd0d91, 0x30a53fd2, 0xf3de9460, 0x3e0e97b0, 0xc7848f74, 0x3224, 0xc6, 0x10a0, 0x5a471ea0, 0xd3250564, 0x8230, 0xd632b330, 0x4f1099f4, 0x0
    dd 0x6d8b4fdf, 0x89a480d9, 0xd60aaaa4, 0x52a5d634, 0xf736826b, 0xadb69cdf, 0xee794f00, 0x57dc, 0x57, 0xc7bc, 0x5055f4fc, 0xc933dbc0, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x4dff5678, 0xf051759b, 0x767401ee, 0x23b17573, 0xaad84eb1, 0x81ad77bb, 0x1fb8a0d3, 0x415c, 0xd7, 0x6924, 0xb6b5e4, 0x79949ca8, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x851e05ae, 0x874115ff, 0x30464080, 0x7b620e2e, 0x5f9b7d6d, 0x18088dcd, 0x60686808, 0x4874, 0x87, 0x8dcc, 0xa23b760c, 0x1b195cd0, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb6aa1387, 0x2f35101e, 0xca72285d, 0xf6aaa65, 0x5c3ad10d, 0xe5ef04f0, 0x8b0ebdd7, 0x7590, 0x87, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x586f25f4, 0x2ddda6cc, 0x8dbe5be8, 0x1acb28f, 0xdaee58d8, 0x5d1e0697, 0x126fc8fb, 0x5754, 0x82, 0x694, 0xc4ec8054, 0x3dca6718, 0xa490, 0x8929d790, 0x207be54, 0x0
    dd 0xa4b23b16, 0x16dc85ea, 0x6419cc83, 0x829643b6, 0xdfbb2d23, 0x827b1a3d, 0x1854a07f, 0x1a3c, 0xd3, 0x1a3c, 0xb75c7f7c, 0x303a6640, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xd5fcbfd3, 0xadad321b, 0x636e4a13, 0x783aa7be, 0xb3babcfd, 0x54cb76f6, 0x3d59147b, 0x21c, 0x87, 0x4694, 0xa358c054, 0x1c36a718, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa5631430, 0x9ede608b, 0xd04714d, 0x12780ffb, 0x9845f2b, 0xaebbdc7f, 0xd0165575, 0x6ab0, 0x6, 0x3704, 0x6402edc4, 0xdce0d488, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x2db371a4, 0x83aea7dd, 0x7bf337b5, 0x2ab5cea3, 0xdb51c530, 0x6e0fc9c4, 0xc0270a6f, 0x1894, 0x16, 0xc9c4, 0xb1052484, 0x29e30b48, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x466bae7e, 0x21e18c4d, 0xa97e0588, 0x67414ed, 0xf61ecd30, 0xd4cb133, 0x5eaacedc, 0x5274, 0x56, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x98049f96, 0x425d4bf9, 0x6c223ce2, 0x50153ca1, 0x72419ec1, 0x8b1ed67c, 0xf4e01190, 0x4e90, 0x86, 0xc4e8, 0xdb71cc68, 0x544fb32c, 0xc54c, 0xa91d558c, 0x21fb3c50, 0x0
    dd 0x27ee6566, 0xc6e3503, 0x888b863e, 0xf5df4e91, 0x63cbc486, 0xa9ad15f8, 0xbb08c25c, 0x7644, 0x97, 0x15f8, 0xd2b96878, 0x4b974f3c, 0x3130, 0x48b1b230, 0xc18f98f4, 0x0
    dd 0xadb302bd, 0xf3e8162c, 0xfcbe7c54, 0x71c94f59, 0x3463c6a, 0x9846a4dd, 0xa78e9b48, 0x17e8, 0x82, 0x4024, 0x1e395ce4, 0x971743a8, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb9350127, 0x4bd76612, 0xa9687fac, 0x4ff5b474, 0x449f34c5, 0x9385a15d, 0x12040751, 0x5720, 0x17, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x551d1044, 0x95f714a7, 0x5e4dd680, 0x793905f1, 0xa341711, 0x99f9c223, 0xfe3d8652, 0x23c8, 0x52, 0x2d3c, 0xd564a27c, 0x4e428940, 0x8660, 0x5e804860, 0xd75e2f24, 0x0
    dd 0x5d255e20, 0x711c0f5e, 0x6e6350a7, 0x92e92216, 0x42d7b462, 0x3f490583, 0x8eef9f27, 0x173c, 0x56, 0xd0e4, 0xfc4831a4, 0x75261868, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x43a03c71, 0xcf4bd44b, 0x193e22f0, 0x53b2b007, 0xaefb1402, 0x55208f4f, 0x3006c00a, 0x6158, 0xc3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x3efdcfe0, 0xe06a25b1, 0xb579267, 0xc5fd3, 0xe4cc093a, 0x89287daf, 0xca75850c, 0x6d10, 0x52, 0x855c, 0xae28b09c, 0x27069760, 0x74, 0xb1232434, 0x2a010af8, 0x0
    dd 0xb4bcbd65, 0xeda1a775, 0xf70b2078, 0x3fa16717, 0x6d963253, 0x57b80e7c, 0x1aa79e3, 0x7720, 0x92, 0xe7c, 0xab869fbc, 0x24648680, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa4459b35, 0xc77373ad, 0x997cc6ba, 0x5b3065fe, 0x352d19d2, 0xcb0046db, 0xaa1fae71, 0x7294, 0x97, 0x46d8, 0xaa151358, 0x22f2fa1c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x63dab1e8, 0x6cfe7745, 0x29a912e3, 0x9af70a4c, 0x4bf16f34, 0x6d45b78d, 0x2ded59a0, 0x2f9c, 0x56, 0xcdbc, 0x9d301afc, 0x160e01c0, 0xbd20, 0xbbc6e320, 0x34a4c9e4, 0x0
    dd 0xb0236681, 0x193e150b, 0x825da296, 0xc89ddc2a, 0x5342ccfa, 0x98b9993d, 0xc35209d3, 0x38a4, 0x12, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x9e3e2373, 0x38a9b5c4, 0x7447b390, 0xc57adcb4, 0x7350202, 0xc961b9d6, 0xc72e3df9, 0x11f4, 0x2, 0x3ff8, 0xecb07278, 0x658e593c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x353fd80b, 0xe5b732d2, 0xb398215, 0xfbbe2244, 0x520fd3b5, 0xbde5504f, 0x354b5d0e, 0x785c, 0x82, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x59e01cd8, 0x592934ae, 0x3aeac73e, 0x6a1a6e5c, 0x9c1984ea, 0xe9dc1397, 0x3dd799f3, 0x2068, 0x92, 0x5118, 0x62b46998, 0xdb92505c, 0x7604, 0xaf57cc4, 0x83d36388, 0x0
    dd 0x47e9d311, 0xad14c2b4, 0x37bb1d91, 0x2beb446b, 0x334c9a8a, 0xccad269f, 0xc991cde9, 0x6950, 0xc3, 0xc244, 0x10f47504, 0x89d25bc8, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xe5759186, 0x2b8d5c49, 0xa281927f, 0xead6168, 0x780bc1c3, 0x9ece9456, 0x7444194e, 0xd08, 0x96, 0x9454, 0xfc8e4214, 0x756c28d8, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x9f9f1d49, 0x88c26df8, 0x5e2e8c68, 0x5cd4881a, 0x2fb1d682, 0xc76b1563, 0x1d28070a, 0x76e8, 0xd3, 0x1560, 0xe1c92760, 0x5aa70e24, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x6f4160e2, 0xea291c8d, 0xf7bdd173, 0x1e990cb2, 0x71635e53, 0x6beb634f, 0xaf9166bc, 0x5af4, 0x46, 0x634c, 0x6c87938c, 0xe5657a50, 0x6368, 0xba98e2e8, 0x3376c9ac, 0x0
    dd 0x3588738c, 0xeb1054c1, 0xa879d7ae, 0xd04e4f8d, 0x6b16b3f5, 0xd43c53bc, 0x8c477ea5, 0x7a2c, 0x12, 0x29e8, 0x44c3a168, 0xbda1882c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x446d094d, 0x66667ce3, 0x9128be0a, 0xd7b580a6, 0x4054445a, 0x10d77dc8, 0x5cb051dc, 0x710c, 0x87, 0xab88, 0x1bc1e108, 0x949fc7cc, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x84f4c032, 0xfab6b57e, 0xb8d818ed, 0x7b1d7f34, 0x65f42d40, 0x36f051b3, 0x87099f83, 0x31f0, 0x57, 0x51b0, 0x53a4aab0, 0xcc829174, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x364d44a7, 0xad9e631c, 0xb900c25b, 0x75d933fa, 0x46f4abc, 0xc92c9971, 0xe822d3aa, 0x65c, 0x7, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x69aa6970, 0x74d77a47, 0xcdc3ca0a, 0xd019d296, 0x7d8fdb25, 0xd4ebba8, 0xa4094f87, 0x3d58, 0x86, 0x9e7c, 0xdffa2fbc, 0x58d81680, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xbe57980b, 0xc42b4ab9, 0x5a144035, 0x7a1e4ce4, 0xaaf6d7a2, 0x3f7218c3, 0x960e9ad9, 0x455c, 0x82, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x1bb43fab, 0xb8697a31, 0xd58b05a3, 0x418ca30d, 0xc1361c71, 0xfe2144db, 0x74d5b3f4, 0x2444, 0x83, 0xaecc, 0xc8eb470c, 0x41c92dd0, 0x1c70, 0x49949970, 0xc2728034, 0x0
    dd 0x87d6ac26, 0x742b51b9, 0x3bf19016, 0xe522d684, 0x5f055224, 0x8e66b26b, 0x4fd98af2, 0x6038, 0x92, 0xa3dc, 0x4a28471c, 0xc3062de0, 0xb268, 0xd92681e8, 0x520468ac, 0x0
    dd 0xcedf9037, 0x524a14a5, 0xb9e52087, 0x2fbfd7e3, 0xd8d49e6d, 0x525b6d33, 0xf0f3bfcd, 0x52a0, 0x93, 0x8f74, 0xae1d0334, 0x26fae9f8, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xc23edbe0, 0x26cdd014, 0x695662bb, 0x3ecf49dc, 0xa95c0717, 0xf405ab80, 0x9b2eda6e, 0x38c, 0x16, 0x8444, 0xa17b9704, 0x1a597dc8, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x1dd7a91a, 0xad6916ce, 0x75353eea, 0xe3c99796, 0xb58e3575, 0x33e86f16, 0x287f7e4d, 0xe7c, 0x83, 0x24f8, 0x12dac778, 0x8bb8ae3c, 0x4e6c, 0xa67b44ac, 0x1f592b70, 0x0
    dd 0x75b44b69, 0x350e43b9, 0x41e01776, 0x1a2e85f6, 0x82cf7c71, 0xbef2cffe, 0x4f7da47e, 0x4fcc, 0x13, 0xcffc, 0x9a01e93c, 0x12dfd000, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x30360cee, 0x93279199, 0x73dc296a, 0xb477b875, 0xdc99814c, 0xf5df6af1, 0xa9a408d4, 0x6000, 0x12, 0x6af0, 0x4c655ff0, 0xc54346b4, 0x170c, 0x66889b4c, 0xdf668210, 0x0
    dd 0x9cebaa1c, 0xc9709f4c, 0xafd20730, 0xe2b66b77, 0xdd831344, 0x2fd1bf4b, 0x14135586, 0x5c64, 0xc2, 0x8094, 0x34eada54, 0xadc8c118, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x82cb0207, 0x4c8329a2, 0xe31b081f, 0x4db738c8, 0xfa490c8e, 0x163a0c5a, 0x6846d9cc, 0x2e18, 0x52, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x8e2b5b68, 0x67dc92a9, 0xace20a92, 0x71cf14a9, 0x98cbc9b, 0x13f0567b, 0xf0afcf1b, 0x7e70, 0x7, 0xb078, 0x4daabaf8, 0xc688a1bc, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x40078aa6, 0x6b6077f3, 0x3591b482, 0x85354192, 0x4e360b4, 0xf3ebdc16, 0xb0462d0d, 0x5c70, 0x7, 0xdc14, 0x8e99dd4, 0x81c78498, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x6633ab40, 0xc9db6636, 0x9ea48000, 0xc6178f29, 0x74edb51, 0x6c600bcc, 0x928676b8, 0x3800, 0x43, 0x8284, 0xc066a144, 0x39448808, 0x7740, 0x576fb340, 0xd04d9a04, 0x0
    dd 0xac11b7af, 0x9d0ea49c, 0xb61b01b7, 0xc405c3af, 0xdadd0f12, 0x398312ba, 0x9640b913, 0x432c, 0xd6, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x7304dd3, 0x48f50ffd, 0x420bacb7, 0x1846a596, 0x9cc833c0, 0x28712691, 0xfa5c9f64, 0xa80, 0x16, 0x2690, 0x3b44b990, 0xb422a054, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x96f1c13c, 0x72b4051a, 0x4d266db3, 0xe86ec7e1, 0xecd701d2, 0x86aba943, 0xaab656ce, 0x1854, 0x92, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa4fadcb5, 0x8f7e5403, 0x3d068115, 0x4dad2b9b, 0x16943fee, 0xd1d4216b, 0x6b788a29, 0x53c8, 0x57, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x111a9d4c, 0xbb2faedc, 0x58394a80, 0xd8a25f8a, 0xf9f41ce, 0x69ef3641, 0x7d42ece, 0x584, 0xc6, 0x8e8c, 0x4bd6bacc, 0xc4b4a190, 0x3610, 0x9722f110, 0x1000d7d4, 0x0
