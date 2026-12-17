; p2i_tgtuse16.asm (P2i Lab): the target of a jump that is taken again and again (the Fast core keeps it decoded).
;
; 274 cases (gen_p2i_lduse.py, seed 1): each of 133 forms (loads, operations, shifts, moves of 8, 16 and 32 bits with the low and the high
; byte registers apart, MOVZX, LEA, MUL, SETcc, stores, operations in memory, PUSH, POP, string instructions..., with every kind of
; address, displacement and immediate) stands at the target of a JMP or a Jcc, at any place in its line, and an instruction that takes up
; the register it wrote follows. The two run once straight on (the reference), then four times from the jump, and must leave the same
; seven registers, flags, stack pointer, top of the stack and memory.
; Port E4: a checksum and the number of cases; or the case, the item (0-6 EAX EBX ECX EDX ESI EDI EBP, 7 flags, 8 ESP, 9 the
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
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov dl, [0xe7a9]
    times 4 nop
    shrd dx, si, 7
    times 4 nop
    call save0
    call setup
    jmp L0
    times 0 nop
L0:
    mov dl, [0xe7a9]
    shrd dx, si, 7
    call save1
    dec byte [PASS]
    jz Q0
    call setup
    jbe L0
Q0:
; case 1
    mov word [CUR], T + 64
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov ah, [0x4184]
    times 4 nop
    mul al
    times 4 nop
    call save0
    call setup
    jmp L1
    times 2 nop
L1:
    mov ah, [0x4184]
    mul al
    call save1
    dec byte [PASS]
    jz Q1
    call setup
    jmp L1
Q1:
; case 2
    mov word [CUR], T + 128
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov ax, [bp+si]
    times 4 nop
    dec eax
    times 4 nop
    call save0
    call setup
    jmp L2
    times 5 nop
L2:
    mov ax, [bp+si]
    dec eax
    call save1
    dec byte [PASS]
    jz Q2
    call setup
    jmp L2
Q2:
; case 3
    mov word [CUR], T + 192
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov esi, [0xec3c]
    times 4 nop
    stosd
    times 4 nop
    call save0
    call setup
    jmp L3
    times 2 nop
L3:
    mov esi, [0xec3c]
    stosd
    call save1
    dec byte [PASS]
    jz Q3
    call setup
    jmp L3
Q3:
; case 4
    mov word [CUR], T + 256
    mov byte [PASS], 4
    call setup
    times 4 nop
    add bl, dh
    times 4 nop
    movzx esi, dx
    times 4 nop
    call save0
    call setup
    jmp L4
    times 11 nop
L4:
    add bl, dh
    movzx esi, dx
    call save1
    dec byte [PASS]
    jz Q4
    call setup
    jmp L4
Q4:
; case 5
    mov word [CUR], T + 320
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmp ah, bh
    times 4 nop
    sub ah, 0x62
    times 4 nop
    call save0
    call setup
    jmp L5
    times 8 nop
L5:
    cmp ah, bh
    sub ah, 0x62
    call save1
    dec byte [PASS]
    jz Q5
    call setup
    jmp L5
Q5:
; case 6
    mov word [CUR], T + 384
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmp ax, bp
    times 4 nop
    add [0x3fa0], eax
    times 4 nop
    call save0
    call setup
    jmp L6
    times 3 nop
L6:
    cmp ax, bp
    add [0x3fa0], eax
    call save1
    dec byte [PASS]
    jz Q6
    call setup
    jnc L6
Q6:
; case 7
    mov word [CUR], T + 448
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmp esi, edx
    times 4 nop
    bt si, si
    times 4 nop
    call save0
    call setup
    jmp L7
    times 2 nop
L7:
    cmp esi, edx
    bt si, si
    call save1
    dec byte [PASS]
    jz Q7
    call setup
    jmp L7
Q7:
; case 8
    mov word [CUR], T + 512
    mov byte [PASS], 4
    call setup
    times 4 nop
    and cl, 0x64
    times 4 nop
    cmpxchg ch, ch
    times 4 nop
    call save0
    call setup
    jmp L8
    times 9 nop
L8:
    and cl, 0x64
    cmpxchg ch, ch
    call save1
    dec byte [PASS]
    jz Q8
    call setup
    jbe L8
Q8:
; case 9
    mov word [CUR], T + 576
    mov byte [PASS], 4
    call setup
    times 4 nop
    adc ah, 0x16
    times 4 nop
    sbb al, al
    times 4 nop
    call save0
    call setup
    jmp L9
    times 7 nop
L9:
    adc ah, 0x16
    sbb al, al
    call save1
    dec byte [PASS]
    jz Q9
    call setup
    jnc L9
Q9:
; case 10
    mov word [CUR], T + 640
    mov byte [PASS], 4
    call setup
    times 4 nop
    sub si, 0x1
    times 4 nop
    shrd esi, ebx, cl
    times 4 nop
    call save0
    call setup
    jmp L10
    times 1 nop
L10:
    sub si, 0x1
    shrd esi, ebx, cl
    call save1
    dec byte [PASS]
    jz Q10
    call setup
    jc L10
Q10:
; case 11
    mov word [CUR], T + 704
    mov byte [PASS], 4
    call setup
    times 4 nop
    and ecx, 0xa40fe37d
    times 4 nop
    neg cl
    times 4 nop
    call save0
    call setup
    jmp L11
    times 3 nop
L11:
    and ecx, 0xa40fe37d
    neg cl
    call save1
    dec byte [PASS]
    jz Q11
    call setup
    jnc L11
Q11:
; case 12
    mov word [CUR], T + 768
    mov byte [PASS], 4
    call setup
    times 4 nop
    add bl, [bx+si]
    times 4 nop
    sbb bl, bl
    times 4 nop
    call save0
    call setup
    jmp L12
    times 6 nop
L12:
    add bl, [bx+si]
    sbb bl, bl
    call save1
    dec byte [PASS]
    jz Q12
    call setup
    jnc L12
Q12:
; case 13
    mov word [CUR], T + 832
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmp ah, [bp+di]
    times 4 nop
    cmp al, 0x3d
    times 4 nop
    call save0
    call setup
    jmp L13
    times 14 nop
L13:
    cmp ah, [bp+di]
    cmp al, 0x3d
    call save1
    dec byte [PASS]
    jz Q13
    call setup
    jmp L13
Q13:
; case 14
    mov word [CUR], T + 896
    mov byte [PASS], 4
    call setup
    times 4 nop
    xor ax, [0x8b52]
    times 4 nop
    imul ax
    times 4 nop
    call save0
    call setup
    jmp L14
    times 5 nop
L14:
    xor ax, [0x8b52]
    imul ax
    call save1
    dec byte [PASS]
    jz Q14
    call setup
    jnc L14
Q14:
; case 15
    mov word [CUR], T + 960
    mov byte [PASS], 4
    call setup
    times 4 nop
    or eax, [bp]
    times 4 nop
    and edx, 0x7f
    times 4 nop
    call save0
    call setup
    jmp L15
    times 6 nop
L15:
    or eax, [bp]
    and edx, 0x7f
    call save1
    dec byte [PASS]
    jz Q15
    call setup
    jmp L15
Q15:
; case 16
    mov word [CUR], T + 1024
    mov byte [PASS], 4
    call setup
    times 4 nop
    ror al, 3
    times 4 nop
    xadd cl, cl
    times 4 nop
    call save0
    call setup
    jmp L16
    times 15 nop
L16:
    ror al, 3
    xadd cl, cl
    call save1
    dec byte [PASS]
    jz Q16
    call setup
    jc L16
Q16:
; case 17
    mov word [CUR], T + 1088
    mov byte [PASS], 4
    call setup
    times 4 nop
    shl ch, 5
    times 4 nop
    js short $+3
    inc di
    times 4 nop
    call save0
    call setup
    jmp L17
    times 9 nop
L17:
    shl ch, 5
    js short $+3
    inc di
    call save1
    dec byte [PASS]
    jz Q17
    call setup
    jnc L17
Q17:
; case 18
    mov word [CUR], T + 1152
    mov byte [PASS], 4
    call setup
    times 4 nop
    rol ax, 1
    times 4 nop
    stosb
    times 4 nop
    call save0
    call setup
    jmp L18
    times 3 nop
L18:
    rol ax, 1
    stosb
    call save1
    dec byte [PASS]
    jz Q18
    call setup
    jmp L18
Q18:
; case 19
    mov word [CUR], T + 1216
    mov byte [PASS], 4
    call setup
    times 4 nop
    rol ebp, 22
    times 4 nop
    mov byte [bp+di], 0xf2
    times 4 nop
    call save0
    call setup
    jmp L19
    times 8 nop
L19:
    rol ebp, 22
    mov byte [bp+di], 0xf2
    call save1
    dec byte [PASS]
    jz Q19
    call setup
    jmp L19
Q19:
; case 20
    mov word [CUR], T + 1280
    mov byte [PASS], 4
    call setup
    times 4 nop
    rol dl, cl
    times 4 nop
    imul di, bp
    times 4 nop
    call save0
    call setup
    jmp L20
    times 0 nop
L20:
    rol dl, cl
    imul di, bp
    call save1
    dec byte [PASS]
    jz Q20
    call setup
    jnc L20
Q20:
; case 21
    mov word [CUR], T + 1344
    mov byte [PASS], 4
    call setup
    times 4 nop
    sar ah, cl
    times 4 nop
    adc si, [bp+di]
    times 4 nop
    call save0
    call setup
    jmp L21
    times 13 nop
L21:
    sar ah, cl
    adc si, [bp+di]
    call save1
    dec byte [PASS]
    jz Q21
    call setup
    jbe L21
Q21:
; case 22
    mov word [CUR], T + 1408
    mov byte [PASS], 4
    call setup
    times 4 nop
    rol di, cl
    times 4 nop
    mov byte [bp+di+0xc1eb], 0x50
    times 4 nop
    call save0
    call setup
    jmp L22
    times 12 nop
L22:
    rol di, cl
    mov byte [bp+di+0xc1eb], 0x50
    call save1
    dec byte [PASS]
    jz Q22
    call setup
    jc L22
Q22:
; case 23
    mov word [CUR], T + 1472
    mov byte [PASS], 4
    call setup
    times 4 nop
    sar esi, cl
    times 4 nop
    lahf
    times 4 nop
    call save0
    call setup
    jmp L23
    times 7 nop
L23:
    sar esi, cl
    lahf
    call save1
    dec byte [PASS]
    jz Q23
    call setup
    jnc L23
Q23:
; case 24
    mov word [CUR], T + 1536
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov bl, al
    times 4 nop
    or bx, [bx+si]
    times 4 nop
    call save0
    call setup
    jmp L24
    times 13 nop
L24:
    mov bl, al
    or bx, [bx+si]
    call save1
    dec byte [PASS]
    jz Q24
    call setup
    jmp L24
Q24:
; case 25
    mov word [CUR], T + 1600
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov ah, cl
    times 4 nop
    mov ecx, eax
    times 4 nop
    call save0
    call setup
    jmp L25
    times 1 nop
L25:
    mov ah, cl
    mov ecx, eax
    call save1
    dec byte [PASS]
    jz Q25
    call setup
    jmp L25
Q25:
; case 26
    mov word [CUR], T + 1664
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov dx, ax
    times 4 nop
    jo short $+3
    inc dx
    times 4 nop
    call save0
    call setup
    jmp L26
    times 0 nop
L26:
    mov dx, ax
    jo short $+3
    inc dx
    call save1
    dec byte [PASS]
    jz Q26
    call setup
    jmp L26
Q26:
; case 27
    mov word [CUR], T + 1728
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov ecx, esi
    times 4 nop
    not cx
    times 4 nop
    call save0
    call setup
    jmp L27
    times 6 nop
L27:
    mov ecx, esi
    not cx
    call save1
    dec byte [PASS]
    jz Q27
    call setup
    jbe L27
Q27:
; case 28
    mov word [CUR], T + 1792
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov dl, 0x33
    times 4 nop
    xchg dx, cx
    times 4 nop
    call save0
    call setup
    jmp L28
    times 2 nop
L28:
    mov dl, 0x33
    xchg dx, cx
    call save1
    dec byte [PASS]
    jz Q28
    call setup
    jc L28
Q28:
; case 29
    mov word [CUR], T + 1856
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov bh, 0x58
    times 4 nop
    xchg ebx, [bx+55]
    times 4 nop
    call save0
    call setup
    jmp L29
    times 8 nop
L29:
    mov bh, 0x58
    xchg ebx, [bx+55]
    call save1
    dec byte [PASS]
    jz Q29
    call setup
    jmp L29
Q29:
; case 30
    mov word [CUR], T + 1920
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov di, 0xf389
    times 4 nop
    sahf
    times 4 nop
    call save0
    call setup
    jmp L30
    times 15 nop
L30:
    mov di, 0xf389
    sahf
    call save1
    dec byte [PASS]
    jz Q30
    call setup
    jbe L30
Q30:
; case 31
    mov word [CUR], T + 1984
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov ebp, 0xbf98488f
    times 4 nop
    lodsd
    times 4 nop
    call save0
    call setup
    jmp L31
    times 0 nop
L31:
    mov ebp, 0xbf98488f
    lodsd
    call save1
    dec byte [PASS]
    jz Q31
    call setup
    jbe L31
Q31:
; case 32
    mov word [CUR], T + 2048
    mov byte [PASS], 4
    call setup
    times 4 nop
    inc dl
    times 4 nop
    not cl
    times 4 nop
    call save0
    call setup
    jmp L32
    times 5 nop
L32:
    inc dl
    not cl
    call save1
    dec byte [PASS]
    jz Q32
    call setup
    jmp L32
Q32:
; case 33
    mov word [CUR], T + 2112
    mov byte [PASS], 4
    call setup
    times 4 nop
    inc bh
    times 4 nop
    adc bx, bx
    times 4 nop
    call save0
    call setup
    jmp L33
    times 2 nop
L33:
    inc bh
    adc bx, bx
    call save1
    dec byte [PASS]
    jz Q33
    call setup
    jmp L33
Q33:
; case 34
    mov word [CUR], T + 2176
    mov byte [PASS], 4
    call setup
    times 4 nop
    dec bx
    times 4 nop
    bsf ebp, ebp
    times 4 nop
    call save0
    call setup
    jmp L34
    times 15 nop
L34:
    dec bx
    bsf ebp, ebp
    call save1
    dec byte [PASS]
    jz Q34
    call setup
    jbe L34
Q34:
; case 35
    mov word [CUR], T + 2240
    mov byte [PASS], 4
    call setup
    times 4 nop
    dec edx
    times 4 nop
    shrd ax, dx, 2
    times 4 nop
    call save0
    call setup
    jmp L35
    times 14 nop
L35:
    dec edx
    shrd ax, dx, 2
    call save1
    dec byte [PASS]
    jz Q35
    call setup
    jmp L35
Q35:
; case 36
    mov word [CUR], T + 2304
    mov byte [PASS], 4
    call setup
    times 4 nop
    not dl
    times 4 nop
    cmp ax, bx
    times 4 nop
    call save0
    call setup
    jmp L36
    times 2 nop
L36:
    not dl
    cmp ax, bx
    call save1
    dec byte [PASS]
    jz Q36
    call setup
    jbe L36
Q36:
; case 37
    mov word [CUR], T + 2368
    mov byte [PASS], 4
    call setup
    times 4 nop
    neg ah
    times 4 nop
    lahf
    times 4 nop
    call save0
    call setup
    jmp L37
    times 14 nop
L37:
    neg ah
    lahf
    call save1
    dec byte [PASS]
    jz Q37
    call setup
    jnc L37
Q37:
; case 38
    mov word [CUR], T + 2432
    mov byte [PASS], 4
    call setup
    times 4 nop
    neg ax
    times 4 nop
    sahf
    times 4 nop
    call save0
    call setup
    jmp L38
    times 4 nop
L38:
    neg ax
    sahf
    call save1
    dec byte [PASS]
    jz Q38
    call setup
    jnc L38
Q38:
; case 39
    mov word [CUR], T + 2496
    mov byte [PASS], 4
    call setup
    times 4 nop
    not ebp
    times 4 nop
    mov byte [0x62a7], 0x76
    times 4 nop
    call save0
    call setup
    jmp L39
    times 12 nop
L39:
    not ebp
    mov byte [0x62a7], 0x76
    call save1
    dec byte [PASS]
    jz Q39
    call setup
    jc L39
Q39:
; case 40
    mov word [CUR], T + 2560
    mov byte [PASS], 4
    call setup
    times 4 nop
    sbb cl, cl
    times 4 nop
    and ch, cl
    times 4 nop
    call save0
    call setup
    jmp L40
    times 11 nop
L40:
    sbb cl, cl
    and ch, cl
    call save1
    dec byte [PASS]
    jz Q40
    call setup
    jmp L40
Q40:
; case 41
    mov word [CUR], T + 2624
    mov byte [PASS], 4
    call setup
    times 4 nop
    sbb dh, dh
    times 4 nop
    xchg dl, dl
    times 4 nop
    call save0
    call setup
    jmp L41
    times 8 nop
L41:
    sbb dh, dh
    xchg dl, dl
    call save1
    dec byte [PASS]
    jz Q41
    call setup
    jbe L41
Q41:
; case 42
    mov word [CUR], T + 2688
    mov byte [PASS], 4
    call setup
    times 4 nop
    sbb bp, bp
    times 4 nop
    rol ebp, cl
    times 4 nop
    call save0
    call setup
    jmp L42
    times 14 nop
L42:
    sbb bp, bp
    rol ebp, cl
    call save1
    dec byte [PASS]
    jz Q42
    call setup
    jmp L42
Q42:
; case 43
    mov word [CUR], T + 2752
    mov byte [PASS], 4
    call setup
    times 4 nop
    sbb ebx, ebx
    times 4 nop
    bsf esi, eax
    times 4 nop
    call save0
    call setup
    jmp L43
    times 8 nop
L43:
    sbb ebx, ebx
    bsf esi, eax
    call save1
    dec byte [PASS]
    jz Q43
    call setup
    jmp L43
Q43:
; case 44
    mov word [CUR], T + 2816
    mov byte [PASS], 4
    call setup
    times 4 nop
    sbb eax, eax
    times 4 nop
    inc si
    times 4 nop
    call save0
    call setup
    jmp L44
    times 15 nop
L44:
    sbb eax, eax
    inc si
    call save1
    dec byte [PASS]
    jz Q44
    call setup
    jmp L44
Q44:
; case 45
    mov word [CUR], T + 2880
    mov byte [PASS], 4
    call setup
    times 4 nop
    xadd bh, ah
    times 4 nop
    and eax, 0x72
    times 4 nop
    call save0
    call setup
    jmp L45
    times 15 nop
L45:
    xadd bh, ah
    and eax, 0x72
    call save1
    dec byte [PASS]
    jz Q45
    call setup
    jnc L45
Q45:
; case 46
    mov word [CUR], T + 2944
    mov byte [PASS], 4
    call setup
    times 4 nop
    sub [0x716a], bp
    times 4 nop
    jp short $+3
    inc ax
    times 4 nop
    call save0
    call setup
    jmp L46
    times 9 nop
L46:
    sub [0x716a], bp
    jp short $+3
    inc ax
    call save1
    dec byte [PASS]
    jz Q46
    call setup
    jmp L46
Q46:
; case 47
    mov word [CUR], T + 3008
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov eax, [bx]
    times 4 nop
    bsr esi, eax
    times 4 nop
    call save0
    call setup
    jmp L47
    times 1 nop
L47:
    mov eax, [bx]
    bsr esi, eax
    call save1
    dec byte [PASS]
    jz Q47
    call setup
    jnc L47
Q47:
; case 48
    mov word [CUR], T + 3072
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov [0x833], bl
    times 4 nop
    sbb edi, esi
    times 4 nop
    call save0
    call setup
    jmp L48
    times 0 nop
L48:
    mov [0x833], bl
    sbb edi, esi
    call save1
    dec byte [PASS]
    jz Q48
    call setup
    jnc L48
Q48:
; case 49
    mov word [CUR], T + 3136
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov [0x40e1], dh
    times 4 nop
    sbb dx, 0x7f
    times 4 nop
    call save0
    call setup
    jmp L49
    times 3 nop
L49:
    mov [0x40e1], dh
    sbb dx, 0x7f
    call save1
    dec byte [PASS]
    jz Q49
    call setup
    jmp L49
Q49:
; case 50
    mov word [CUR], T + 3200
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov [0x74a4], bp
    times 4 nop
    mov dl, [0xe90b]
    times 4 nop
    call save0
    call setup
    jmp L50
    times 15 nop
L50:
    mov [0x74a4], bp
    mov dl, [0xe90b]
    call save1
    dec byte [PASS]
    jz Q50
    call setup
    jmp L50
Q50:
; case 51
    mov word [CUR], T + 3264
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov [bp+si], esi
    times 4 nop
    aam 16
    times 4 nop
    call save0
    call setup
    jmp L51
    times 5 nop
L51:
    mov [bp+si], esi
    aam 16
    call save1
    dec byte [PASS]
    jz Q51
    call setup
    jmp L51
Q51:
; case 52
    mov word [CUR], T + 3328
    mov byte [PASS], 4
    call setup
    times 4 nop
    xchg al, ah
    times 4 nop
    sbb al, al
    times 4 nop
    call save0
    call setup
    jmp L52
    times 3 nop
L52:
    xchg al, ah
    sbb al, al
    call save1
    dec byte [PASS]
    jz Q52
    call setup
    jnc L52
Q52:
; case 53
    mov word [CUR], T + 3392
    mov byte [PASS], 4
    call setup
    times 4 nop
    xchg bx, di
    times 4 nop
    sub ah, [0xebe0]
    times 4 nop
    call save0
    call setup
    jmp L53
    times 13 nop
L53:
    xchg bx, di
    sub ah, [0xebe0]
    call save1
    dec byte [PASS]
    jz Q53
    call setup
    jmp L53
Q53:
; case 54
    mov word [CUR], T + 3456
    mov byte [PASS], 4
    call setup
    times 4 nop
    xchg edx, edi
    times 4 nop
    mov [0x4a48], dx
    times 4 nop
    call save0
    call setup
    jmp L54
    times 1 nop
L54:
    xchg edx, edi
    mov [0x4a48], dx
    call save1
    dec byte [PASS]
    jz Q54
    call setup
    jmp L54
Q54:
; case 55
    mov word [CUR], T + 3520
    mov byte [PASS], 4
    call setup
    times 4 nop
    adc cl, al
    times 4 nop
    imul ecx, ecx
    times 4 nop
    call save0
    call setup
    jmp L55
    times 15 nop
L55:
    adc cl, al
    imul ecx, ecx
    call save1
    dec byte [PASS]
    jz Q55
    call setup
    jc L55
Q55:
; case 56
    mov word [CUR], T + 3584
    mov byte [PASS], 4
    call setup
    times 4 nop
    adc dx, dx
    times 4 nop
    mov dl, 0x6c
    times 4 nop
    call save0
    call setup
    jmp L56
    times 13 nop
L56:
    adc dx, dx
    mov dl, 0x6c
    call save1
    dec byte [PASS]
    jz Q56
    call setup
    jc L56
Q56:
; case 57
    mov word [CUR], T + 3648
    mov byte [PASS], 4
    call setup
    times 4 nop
    adc edx, esi
    times 4 nop
    add dl, 0xaf
    times 4 nop
    call save0
    call setup
    jmp L57
    times 12 nop
L57:
    adc edx, esi
    add dl, 0xaf
    call save1
    dec byte [PASS]
    jz Q57
    call setup
    jnc L57
Q57:
; case 58
    mov word [CUR], T + 3712
    mov byte [PASS], 4
    call setup
    times 4 nop
    xchg cl, [0x8cc0]
    times 4 nop
    sbb si, si
    times 4 nop
    call save0
    call setup
    jmp L58
    times 10 nop
L58:
    xchg cl, [0x8cc0]
    sbb si, si
    call save1
    dec byte [PASS]
    jz Q58
    call setup
    jmp L58
Q58:
; case 59
    mov word [CUR], T + 3776
    mov byte [PASS], 4
    call setup
    times 4 nop
    xchg cx, [0x35a8]
    times 4 nop
    adc dx, cx
    times 4 nop
    call save0
    call setup
    jmp L59
    times 15 nop
L59:
    xchg cx, [0x35a8]
    adc dx, cx
    call save1
    dec byte [PASS]
    jz Q59
    call setup
    jmp L59
Q59:
; case 60
    mov word [CUR], T + 3840
    mov byte [PASS], 4
    call setup
    times 4 nop
    xchg esi, [0x924]
    times 4 nop
    mov di, [bp+si]
    times 4 nop
    call save0
    call setup
    jmp L60
    times 10 nop
L60:
    xchg esi, [0x924]
    mov di, [bp+si]
    call save1
    dec byte [PASS]
    jz Q60
    call setup
    jmp L60
Q60:
; case 61
    mov word [CUR], T + 3904
    mov byte [PASS], 4
    call setup
    times 4 nop
    sbb [bx+di], bl
    times 4 nop
    mov edi, 0x2d467f51
    times 4 nop
    call save0
    call setup
    jmp L61
    times 11 nop
L61:
    sbb [bx+di], bl
    mov edi, 0x2d467f51
    call save1
    dec byte [PASS]
    jz Q61
    call setup
    jc L61
Q61:
; case 62
    mov word [CUR], T + 3968
    mov byte [PASS], 4
    call setup
    times 4 nop
    or [0x23aa], di
    times 4 nop
    and ebx, ebp
    times 4 nop
    call save0
    call setup
    jmp L62
    times 5 nop
L62:
    or [0x23aa], di
    and ebx, ebp
    call save1
    dec byte [PASS]
    jz Q62
    call setup
    jnc L62
Q62:
; case 63
    mov word [CUR], T + 4032
    mov byte [PASS], 4
    call setup
    times 4 nop
    or [0x2c30], ebp
    times 4 nop
    mov bp, [0xe5ea]
    times 4 nop
    call save0
    call setup
    jmp L63
    times 4 nop
L63:
    or [0x2c30], ebp
    mov bp, [0xe5ea]
    call save1
    dec byte [PASS]
    jz Q63
    call setup
    jnc L63
Q63:
; case 64
    mov word [CUR], T + 4096
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov [0xa681], al
    times 4 nop
    movsx edx, word [0x7114]
    times 4 nop
    call save0
    call setup
    jmp L64
    times 11 nop
L64:
    mov [0xa681], al
    movsx edx, word [0x7114]
    call save1
    dec byte [PASS]
    jz Q64
    call setup
    jmp L64
Q64:
; case 65
    mov word [CUR], T + 4160
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov [0xd764], cx
    times 4 nop
    sbb dl, [bx]
    times 4 nop
    call save0
    call setup
    jmp L65
    times 3 nop
L65:
    mov [0xd764], cx
    sbb dl, [bx]
    call save1
    dec byte [PASS]
    jz Q65
    call setup
    jbe L65
Q65:
; case 66
    mov word [CUR], T + 4224
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov [bp+si+0x878e], ebx
    times 4 nop
    stc
    times 4 nop
    call save0
    call setup
    jmp L66
    times 7 nop
L66:
    mov [bp+si+0x878e], ebx
    stc
    call save1
    dec byte [PASS]
    jz Q66
    call setup
    jc L66
Q66:
; case 67
    mov word [CUR], T + 4288
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov byte [0x24c4], 0x6e
    times 4 nop
    mov [0xa226], dh
    times 4 nop
    call save0
    call setup
    jmp L67
    times 13 nop
L67:
    mov byte [0x24c4], 0x6e
    mov [0xa226], dh
    call save1
    dec byte [PASS]
    jz Q67
    call setup
    jnc L67
Q67:
; case 68
    mov word [CUR], T + 4352
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov word [si], 0x9feb
    times 4 nop
    mul bl
    times 4 nop
    call save0
    call setup
    jmp L68
    times 2 nop
L68:
    mov word [si], 0x9feb
    mul bl
    call save1
    dec byte [PASS]
    jz Q68
    call setup
    jbe L68
Q68:
; case 69
    mov word [CUR], T + 4416
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov dword [0x3d68], 0x7fcba899
    times 4 nop
    sbb edx, edx
    times 4 nop
    call save0
    call setup
    jmp L69
    times 4 nop
L69:
    mov dword [0x3d68], 0x7fcba899
    sbb edx, edx
    call save1
    dec byte [PASS]
    jz Q69
    call setup
    jmp L69
Q69:
; case 70
    mov word [CUR], T + 4480
    mov byte [PASS], 4
    call setup
    times 4 nop
    add [bx+di], cl
    times 4 nop
    mov edi, 0xcfa36ffa
    times 4 nop
    call save0
    call setup
    jmp L70
    times 6 nop
L70:
    add [bx+di], cl
    mov edi, 0xcfa36ffa
    call save1
    dec byte [PASS]
    jz Q70
    call setup
    jc L70
Q70:
; case 71
    mov word [CUR], T + 4544
    mov byte [PASS], 4
    call setup
    times 4 nop
    xor [0x4b8], cx
    times 4 nop
    cwde
    times 4 nop
    call save0
    call setup
    jmp L71
    times 0 nop
L71:
    xor [0x4b8], cx
    cwde
    call save1
    dec byte [PASS]
    jz Q71
    call setup
    jc L71
Q71:
; case 72
    mov word [CUR], T + 4608
    mov byte [PASS], 4
    call setup
    times 4 nop
    sbb [0x2d4c], edi
    times 4 nop
    pop cx
    times 4 nop
    call save0
    call setup
    jmp L72
    times 7 nop
L72:
    sbb [0x2d4c], edi
    pop cx
    call save1
    dec byte [PASS]
    jz Q72
    call setup
    jnc L72
Q72:
; case 73
    mov word [CUR], T + 4672
    mov byte [PASS], 4
    call setup
    times 4 nop
    or byte [0x93df], 0x28
    times 4 nop
    not cl
    times 4 nop
    call save0
    call setup
    jmp L73
    times 13 nop
L73:
    or byte [0x93df], 0x28
    not cl
    call save1
    dec byte [PASS]
    jz Q73
    call setup
    jc L73
Q73:
; case 74
    mov word [CUR], T + 4736
    mov byte [PASS], 4
    call setup
    times 4 nop
    xor word [0x8c00], 0x1a
    times 4 nop
    sahf
    times 4 nop
    call save0
    call setup
    jmp L74
    times 9 nop
L74:
    xor word [0x8c00], 0x1a
    sahf
    call save1
    dec byte [PASS]
    jz Q74
    call setup
    jmp L74
Q74:
; case 75
    mov word [CUR], T + 4800
    mov byte [PASS], 4
    call setup
    times 4 nop
    sbb dword [0x6ea0], 0x6f
    times 4 nop
    mul cl
    times 4 nop
    call save0
    call setup
    jmp L75
    times 3 nop
L75:
    sbb dword [0x6ea0], 0x6f
    mul cl
    call save1
    dec byte [PASS]
    jz Q75
    call setup
    jmp L75
Q75:
; case 76
    mov word [CUR], T + 4864
    mov byte [PASS], 4
    call setup
    times 4 nop
    ror byte [0x2af8], cl
    times 4 nop
    rcr bx, 1
    times 4 nop
    call save0
    call setup
    jmp L76
    times 6 nop
L76:
    ror byte [0x2af8], cl
    rcr bx, 1
    call save1
    dec byte [PASS]
    jz Q76
    call setup
    jbe L76
Q76:
; case 77
    mov word [CUR], T + 4928
    mov byte [PASS], 4
    call setup
    times 4 nop
    shr word [bp+di], 4
    times 4 nop
    cmp edx, [0xc120]
    times 4 nop
    call save0
    call setup
    jmp L77
    times 2 nop
L77:
    shr word [bp+di], 4
    cmp edx, [0xc120]
    call save1
    dec byte [PASS]
    jz Q77
    call setup
    jbe L77
Q77:
; case 78
    mov word [CUR], T + 4992
    mov byte [PASS], 4
    call setup
    times 4 nop
    shr dword [0xb914], 1
    times 4 nop
    sub ecx, ebx
    times 4 nop
    call save0
    call setup
    jmp L78
    times 8 nop
L78:
    shr dword [0xb914], 1
    sub ecx, ebx
    call save1
    dec byte [PASS]
    jz Q78
    call setup
    jnc L78
Q78:
; case 79
    mov word [CUR], T + 5056
    mov byte [PASS], 4
    call setup
    times 4 nop
    not dl
    times 4 nop
    imul bl
    times 4 nop
    call save0
    call setup
    jmp L79
    times 14 nop
L79:
    not dl
    imul bl
    call save1
    dec byte [PASS]
    jz Q79
    call setup
    jmp L79
Q79:
; case 80
    mov word [CUR], T + 5120
    mov byte [PASS], 4
    call setup
    times 4 nop
    salc
    times 4 nop
    and cx, bx
    times 4 nop
    call save0
    call setup
    jmp L80
    times 11 nop
L80:
    salc
    and cx, bx
    call save1
    dec byte [PASS]
    jz Q80
    call setup
    jbe L80
Q80:
; case 81
    mov word [CUR], T + 5184
    mov byte [PASS], 4
    call setup
    times 4 nop
    push bx
    times 4 nop
    ror bh, cl
    times 4 nop
    call save0
    call setup
    jmp L81
    times 14 nop
L81:
    push bx
    ror bh, cl
    call save1
    dec byte [PASS]
    jz Q81
    call setup
    jnc L81
Q81:
; case 82
    mov word [CUR], T + 5248
    mov byte [PASS], 4
    call setup
    times 4 nop
    imul bl
    times 4 nop
    mov ah, ah
    times 4 nop
    call save0
    call setup
    jmp L82
    times 15 nop
L82:
    imul bl
    mov ah, ah
    call save1
    dec byte [PASS]
    jz Q82
    call setup
    jnc L82
Q82:
; case 83
    mov word [CUR], T + 5312
    mov byte [PASS], 4
    call setup
    times 4 nop
    mul cx
    times 4 nop
    xchg eax, edi
    times 4 nop
    call save0
    call setup
    jmp L83
    times 7 nop
L83:
    mul cx
    xchg eax, edi
    call save1
    dec byte [PASS]
    jz Q83
    call setup
    jnc L83
Q83:
; case 84
    mov word [CUR], T + 5376
    mov byte [PASS], 4
    call setup
    times 4 nop
    mul ebp
    times 4 nop
    neg al
    times 4 nop
    call save0
    call setup
    jmp L84
    times 1 nop
L84:
    mul ebp
    neg al
    call save1
    dec byte [PASS]
    jz Q84
    call setup
    jc L84
Q84:
; case 85
    mov word [CUR], T + 5440
    mov byte [PASS], 4
    call setup
    times 4 nop
    rcl cl, 3
    times 4 nop
    rcl cl, 1
    times 4 nop
    call save0
    call setup
    jmp L85
    times 0 nop
L85:
    rcl cl, 3
    rcl cl, 1
    call save1
    dec byte [PASS]
    jz Q85
    call setup
    jbe L85
Q85:
; case 86
    mov word [CUR], T + 5504
    mov byte [PASS], 4
    call setup
    times 4 nop
    rcl ax, 1
    times 4 nop
    movzx eax, word [bp+di]
    times 4 nop
    call save0
    call setup
    jmp L86
    times 9 nop
L86:
    rcl ax, 1
    movzx eax, word [bp+di]
    call save1
    dec byte [PASS]
    jz Q86
    call setup
    jnc L86
Q86:
; case 87
    mov word [CUR], T + 5568
    mov byte [PASS], 4
    call setup
    times 4 nop
    rcl edi, cl
    times 4 nop
    setz al
    times 4 nop
    call save0
    call setup
    jmp L87
    times 13 nop
L87:
    rcl edi, cl
    setz al
    call save1
    dec byte [PASS]
    jz Q87
    call setup
    jnc L87
Q87:
; case 88
    mov word [CUR], T + 5632
    mov byte [PASS], 4
    call setup
    times 4 nop
    movsx esi, byte [0xe0c1]
    times 4 nop
    movsx edi, dl
    times 4 nop
    call save0
    call setup
    jmp L88
    times 7 nop
L88:
    movsx esi, byte [0xe0c1]
    movsx edi, dl
    call save1
    dec byte [PASS]
    jz Q88
    call setup
    jbe L88
Q88:
; case 89
    mov word [CUR], T + 5696
    mov byte [PASS], 4
    call setup
    times 4 nop
    movsx ecx, word [bx+si]
    times 4 nop
    movsx edi, cl
    times 4 nop
    call save0
    call setup
    jmp L89
    times 11 nop
L89:
    movsx ecx, word [bx+si]
    movsx edi, cl
    call save1
    dec byte [PASS]
    jz Q89
    call setup
    jmp L89
Q89:
; case 90
    mov word [CUR], T + 5760
    mov byte [PASS], 4
    call setup
    times 4 nop
    movzx ebp, byte [0xeb22]
    times 4 nop
    inc eax
    times 4 nop
    call save0
    call setup
    jmp L90
    times 14 nop
L90:
    movzx ebp, byte [0xeb22]
    inc eax
    call save1
    dec byte [PASS]
    jz Q90
    call setup
    jnc L90
Q90:
; case 91
    mov word [CUR], T + 5824
    mov byte [PASS], 4
    call setup
    times 4 nop
    movsx ecx, word [bx+di]
    times 4 nop
    aaa
    times 4 nop
    call save0
    call setup
    jmp L91
    times 5 nop
L91:
    movsx ecx, word [bx+di]
    aaa
    call save1
    dec byte [PASS]
    jz Q91
    call setup
    jmp L91
Q91:
; case 92
    mov word [CUR], T + 5888
    mov byte [PASS], 4
    call setup
    times 4 nop
    movsx cx, cl
    times 4 nop
    adc cl, ah
    times 4 nop
    call save0
    call setup
    jmp L92
    times 6 nop
L92:
    movsx cx, cl
    adc cl, ah
    call save1
    dec byte [PASS]
    jz Q92
    call setup
    jc L92
Q92:
; case 93
    mov word [CUR], T + 5952
    mov byte [PASS], 4
    call setup
    times 4 nop
    movzx edx, bp
    times 4 nop
    lodsd
    times 4 nop
    call save0
    call setup
    jmp L93
    times 8 nop
L93:
    movzx edx, bp
    lodsd
    call save1
    dec byte [PASS]
    jz Q93
    call setup
    jbe L93
Q93:
; case 94
    mov word [CUR], T + 6016
    mov byte [PASS], 4
    call setup
    times 4 nop
    movsx si, bh
    times 4 nop
    inc esi
    times 4 nop
    call save0
    call setup
    jmp L94
    times 6 nop
L94:
    movsx si, bh
    inc esi
    call save1
    dec byte [PASS]
    jz Q94
    call setup
    jnc L94
Q94:
; case 95
    mov word [CUR], T + 6080
    mov byte [PASS], 4
    call setup
    times 4 nop
    shld bp, si, 4
    times 4 nop
    xadd bh, al
    times 4 nop
    call save0
    call setup
    jmp L95
    times 5 nop
L95:
    shld bp, si, 4
    xadd bh, al
    call save1
    dec byte [PASS]
    jz Q95
    call setup
    jc L95
Q95:
; case 96
    mov word [CUR], T + 6144
    mov byte [PASS], 4
    call setup
    times 4 nop
    shrd ecx, esi, 15
    times 4 nop
    sbb cl, 0x1
    times 4 nop
    call save0
    call setup
    jmp L96
    times 1 nop
L96:
    shrd ecx, esi, 15
    sbb cl, 0x1
    call save1
    dec byte [PASS]
    jz Q96
    call setup
    jmp L96
Q96:
; case 97
    mov word [CUR], T + 6208
    mov byte [PASS], 4
    call setup
    times 4 nop
    imul cx, bp
    times 4 nop
    rol byte [0x881c], 6
    times 4 nop
    call save0
    call setup
    jmp L97
    times 0 nop
L97:
    imul cx, bp
    rol byte [0x881c], 6
    call save1
    dec byte [PASS]
    jz Q97
    call setup
    jnc L97
Q97:
; case 98
    mov word [CUR], T + 6272
    mov byte [PASS], 4
    call setup
    times 4 nop
    imul eax, ecx
    times 4 nop
    mov ax, [0xe7bc]
    times 4 nop
    call save0
    call setup
    jmp L98
    times 1 nop
L98:
    imul eax, ecx
    mov ax, [0xe7bc]
    call save1
    dec byte [PASS]
    jz Q98
    call setup
    jmp L98
Q98:
; case 99
    mov word [CUR], T + 6336
    mov byte [PASS], 4
    call setup
    times 4 nop
    bt ax, si
    times 4 nop
    neg ah
    times 4 nop
    call save0
    call setup
    jmp L99
    times 9 nop
L99:
    bt ax, si
    neg ah
    call save1
    dec byte [PASS]
    jz Q99
    call setup
    jnc L99
Q99:
; case 100
    mov word [CUR], T + 6400
    mov byte [PASS], 4
    call setup
    times 4 nop
    btr edx, ebx
    times 4 nop
    sar dh, cl
    times 4 nop
    call save0
    call setup
    jmp L100
    times 9 nop
L100:
    btr edx, ebx
    sar dh, cl
    call save1
    dec byte [PASS]
    jz Q100
    call setup
    jnc L100
Q100:
; case 101
    mov word [CUR], T + 6464
    mov byte [PASS], 4
    call setup
    times 4 nop
    bsr eax, esi
    times 4 nop
    mov [si], bl
    times 4 nop
    call save0
    call setup
    jmp L101
    times 12 nop
L101:
    bsr eax, esi
    mov [si], bl
    call save1
    dec byte [PASS]
    jz Q101
    call setup
    jc L101
Q101:
; case 102
    mov word [CUR], T + 6528
    mov byte [PASS], 4
    call setup
    times 4 nop
    setbe dl
    times 4 nop
    mov dl, 0x77
    times 4 nop
    call save0
    call setup
    jmp L102
    times 2 nop
L102:
    setbe dl
    mov dl, 0x77
    call save1
    dec byte [PASS]
    jz Q102
    call setup
    jnc L102
Q102:
; case 103
    mov word [CUR], T + 6592
    mov byte [PASS], 4
    call setup
    times 4 nop
    setz bh
    times 4 nop
    and bx, dx
    times 4 nop
    call save0
    call setup
    jmp L103
    times 14 nop
L103:
    setz bh
    and bx, dx
    call save1
    dec byte [PASS]
    jz Q103
    call setup
    jnc L103
Q103:
; case 104
    mov word [CUR], T + 6656
    mov byte [PASS], 4
    call setup
    times 4 nop
    lea cx, [si]
    times 4 nop
    xchg ecx, eax
    times 4 nop
    call save0
    call setup
    jmp L104
    times 15 nop
L104:
    lea cx, [si]
    xchg ecx, eax
    call save1
    dec byte [PASS]
    jz Q104
    call setup
    jbe L104
Q104:
; case 105
    mov word [CUR], T + 6720
    mov byte [PASS], 4
    call setup
    times 4 nop
    bswap edi
    times 4 nop
    add dword [di], 0x79
    times 4 nop
    call save0
    call setup
    jmp L105
    times 11 nop
L105:
    bswap edi
    add dword [di], 0x79
    call save1
    dec byte [PASS]
    jz Q105
    call setup
    jbe L105
Q105:
; case 106
    mov word [CUR], T + 6784
    mov byte [PASS], 4
    call setup
    times 4 nop
    cwd
    times 4 nop
    pop bx
    times 4 nop
    call save0
    call setup
    jmp L106
    times 2 nop
L106:
    cwd
    pop bx
    call save1
    dec byte [PASS]
    jz Q106
    call setup
    jbe L106
Q106:
; case 107
    mov word [CUR], T + 6848
    mov byte [PASS], 4
    call setup
    times 4 nop
    jz short $+3
    inc bx
    times 4 nop
    neg bh
    times 4 nop
    call save0
    call setup
    jmp L107
    times 10 nop
L107:
    jz short $+3
    inc bx
    neg bh
    call save1
    dec byte [PASS]
    jz Q107
    call setup
    jbe L107
Q107:
; case 108
    mov word [CUR], T + 6912
    mov byte [PASS], 4
    call setup
    times 4 nop
    push di
    times 4 nop
    adc bp, ax
    times 4 nop
    call save0
    call setup
    jmp L108
    times 8 nop
L108:
    push di
    adc bp, ax
    call save1
    dec byte [PASS]
    jz Q108
    call setup
    jnc L108
Q108:
; case 109
    mov word [CUR], T + 6976
    mov byte [PASS], 4
    call setup
    times 4 nop
    push word [0xd314]
    times 4 nop
    xchg bp, dx
    times 4 nop
    call save0
    call setup
    jmp L109
    times 8 nop
L109:
    push word [0xd314]
    xchg bp, dx
    call save1
    dec byte [PASS]
    jz Q109
    call setup
    jmp L109
Q109:
; case 110
    mov word [CUR], T + 7040
    mov byte [PASS], 4
    call setup
    times 4 nop
    pop cx
    times 4 nop
    mov cx, 0xb5ce
    times 4 nop
    call save0
    call setup
    jmp L110
    times 6 nop
L110:
    pop cx
    mov cx, 0xb5ce
    call save1
    dec byte [PASS]
    jz Q110
    call setup
    jc L110
Q110:
; case 111
    mov word [CUR], T + 7104
    mov byte [PASS], 4
    call setup
    times 4 nop
    xlatb
    times 4 nop
    adc [0x958e], ax
    times 4 nop
    call save0
    call setup
    jmp L111
    times 15 nop
L111:
    xlatb
    adc [0x958e], ax
    call save1
    dec byte [PASS]
    jz Q111
    call setup
    jbe L111
Q111:
; case 112
    mov word [CUR], T + 7168
    mov byte [PASS], 4
    call setup
    times 4 nop
    salc
    times 4 nop
    mov eax, 0xc9b20b8e
    times 4 nop
    call save0
    call setup
    jmp L112
    times 4 nop
L112:
    salc
    mov eax, 0xc9b20b8e
    call save1
    dec byte [PASS]
    jz Q112
    call setup
    jc L112
Q112:
; case 113
    mov word [CUR], T + 7232
    mov byte [PASS], 4
    call setup
    times 4 nop
    aam
    times 4 nop
    mov ax, [0xb16c]
    times 4 nop
    call save0
    call setup
    jmp L113
    times 5 nop
L113:
    aam
    mov ax, [0xb16c]
    call save1
    dec byte [PASS]
    jz Q113
    call setup
    jmp L113
Q113:
; case 114
    mov word [CUR], T + 7296
    mov byte [PASS], 4
    call setup
    times 4 nop
    aad 58
    times 4 nop
    sbb dh, bl
    times 4 nop
    call save0
    call setup
    jmp L114
    times 4 nop
L114:
    aad 58
    sbb dh, bl
    call save1
    dec byte [PASS]
    jz Q114
    call setup
    jnc L114
Q114:
; case 115
    mov word [CUR], T + 7360
    mov byte [PASS], 4
    call setup
    times 4 nop
    lahf
    times 4 nop
    stosd
    times 4 nop
    call save0
    call setup
    jmp L115
    times 0 nop
L115:
    lahf
    stosd
    call save1
    dec byte [PASS]
    jz Q115
    call setup
    jmp L115
Q115:
; case 116
    mov word [CUR], T + 7424
    mov byte [PASS], 4
    call setup
    times 4 nop
    sahf
    times 4 nop
    sbb [0xa030], bp
    times 4 nop
    call save0
    call setup
    jmp L116
    times 9 nop
L116:
    sahf
    sbb [0xa030], bp
    call save1
    dec byte [PASS]
    jz Q116
    call setup
    jc L116
Q116:
; case 117
    mov word [CUR], T + 7488
    mov byte [PASS], 4
    call setup
    times 4 nop
    aas
    times 4 nop
    lodsd
    times 4 nop
    call save0
    call setup
    jmp L117
    times 8 nop
L117:
    aas
    lodsd
    call save1
    dec byte [PASS]
    jz Q117
    call setup
    jnc L117
Q117:
; case 118
    mov word [CUR], T + 7552
    mov byte [PASS], 4
    call setup
    times 4 nop
    stc
    times 4 nop
    bswap ecx
    times 4 nop
    call save0
    call setup
    jmp L118
    times 12 nop
L118:
    stc
    bswap ecx
    call save1
    dec byte [PASS]
    jz Q118
    call setup
    jbe L118
Q118:
; case 119
    mov word [CUR], T + 7616
    mov byte [PASS], 4
    call setup
    times 4 nop
    xadd dl, bh
    times 4 nop
    bswap ebp
    times 4 nop
    call save0
    call setup
    jmp L119
    times 7 nop
L119:
    xadd dl, bh
    bswap ebp
    call save1
    dec byte [PASS]
    jz Q119
    call setup
    jmp L119
Q119:
; case 120
    mov word [CUR], T + 7680
    mov byte [PASS], 4
    call setup
    times 4 nop
    xadd ah, cl
    times 4 nop
    shr dl, cl
    times 4 nop
    call save0
    call setup
    jmp L120
    times 8 nop
L120:
    xadd ah, cl
    shr dl, cl
    call save1
    dec byte [PASS]
    jz Q120
    call setup
    jmp L120
Q120:
; case 121
    mov word [CUR], T + 7744
    mov byte [PASS], 4
    call setup
    times 4 nop
    xadd dx, bx
    times 4 nop
    aad 84
    times 4 nop
    call save0
    call setup
    jmp L121
    times 5 nop
L121:
    xadd dx, bx
    aad 84
    call save1
    dec byte [PASS]
    jz Q121
    call setup
    jbe L121
Q121:
; case 122
    mov word [CUR], T + 7808
    mov byte [PASS], 4
    call setup
    times 4 nop
    xadd ebp, esi
    times 4 nop
    xchg esi, ebp
    times 4 nop
    call save0
    call setup
    jmp L122
    times 7 nop
L122:
    xadd ebp, esi
    xchg esi, ebp
    call save1
    dec byte [PASS]
    jz Q122
    call setup
    jbe L122
Q122:
; case 123
    mov word [CUR], T + 7872
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmpxchg al, al
    times 4 nop
    aad
    times 4 nop
    call save0
    call setup
    jmp L123
    times 14 nop
L123:
    cmpxchg al, al
    aad
    call save1
    dec byte [PASS]
    jz Q123
    call setup
    jnc L123
Q123:
; case 124
    mov word [CUR], T + 7936
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmpxchg ch, cl
    times 4 nop
    lodsb
    times 4 nop
    call save0
    call setup
    jmp L124
    times 3 nop
L124:
    cmpxchg ch, cl
    lodsb
    call save1
    dec byte [PASS]
    jz Q124
    call setup
    jc L124
Q124:
; case 125
    mov word [CUR], T + 8000
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmpxchg bp, dx
    times 4 nop
    sar word [bp+96], cl
    times 4 nop
    call save0
    call setup
    jmp L125
    times 7 nop
L125:
    cmpxchg bp, dx
    sar word [bp+96], cl
    call save1
    dec byte [PASS]
    jz Q125
    call setup
    jnc L125
Q125:
; case 126
    mov word [CUR], T + 8064
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmpxchg ebp, eax
    times 4 nop
    mov byte [bp+di], 0x2a
    times 4 nop
    call save0
    call setup
    jmp L126
    times 2 nop
L126:
    cmpxchg ebp, eax
    mov byte [bp+di], 0x2a
    call save1
    dec byte [PASS]
    jz Q126
    call setup
    jmp L126
Q126:
; case 127
    mov word [CUR], T + 8128
    mov byte [PASS], 4
    call setup
    times 4 nop
    lodsb
    times 4 nop
    xor [0x2996], al
    times 4 nop
    call save0
    call setup
    jmp L127
    times 11 nop
L127:
    lodsb
    xor [0x2996], al
    call save1
    dec byte [PASS]
    jz Q127
    call setup
    jmp L127
Q127:
; case 128
    mov word [CUR], T + 8192
    mov byte [PASS], 4
    call setup
    times 4 nop
    lodsd
    times 4 nop
    mov ah, ch
    times 4 nop
    call save0
    call setup
    jmp L128
    times 8 nop
L128:
    lodsd
    mov ah, ch
    call save1
    dec byte [PASS]
    jz Q128
    call setup
    jbe L128
Q128:
; case 129
    mov word [CUR], T + 8256
    mov byte [PASS], 4
    call setup
    times 4 nop
    stosb
    times 4 nop
    cmp di, di
    times 4 nop
    call save0
    call setup
    jmp L129
    times 13 nop
L129:
    stosb
    cmp di, di
    call save1
    dec byte [PASS]
    jz Q129
    call setup
    jc L129
Q129:
; case 130
    mov word [CUR], T + 8320
    mov byte [PASS], 4
    call setup
    times 4 nop
    stosd
    times 4 nop
    xlatb
    times 4 nop
    call save0
    call setup
    jmp L130
    times 4 nop
L130:
    stosd
    xlatb
    call save1
    dec byte [PASS]
    jz Q130
    call setup
    jnc L130
Q130:
; case 131
    mov word [CUR], T + 8384
    mov byte [PASS], 4
    call setup
    times 4 nop
    movsb
    times 4 nop
    shl si, cl
    times 4 nop
    call save0
    call setup
    jmp L131
    times 3 nop
L131:
    movsb
    shl si, cl
    call save1
    dec byte [PASS]
    jz Q131
    call setup
    jmp L131
Q131:
; case 132
    mov word [CUR], T + 8448
    mov byte [PASS], 4
    call setup
    times 4 nop
    movsd
    times 4 nop
    rcl bp, 1
    times 4 nop
    call save0
    call setup
    jmp L132
    times 3 nop
L132:
    movsd
    rcl bp, 1
    call save1
    dec byte [PASS]
    jz Q132
    call setup
    jmp L132
Q132:
; case 133
    mov word [CUR], T + 8512
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov dl, [0x2213]
    times 4 nop
    adc dl, dl
    times 4 nop
    call save0
    call setup
    jmp L133
    times 14 nop
L133:
    mov dl, [0x2213]
    adc dl, dl
    call save1
    dec byte [PASS]
    jz Q133
    call setup
    jmp L133
Q133:
; case 134
    mov word [CUR], T + 8576
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov dh, [si-111]
    times 4 nop
    xor bh, [0x3e82]
    times 4 nop
    call save0
    call setup
    jmp L134
    times 2 nop
L134:
    mov dh, [si-111]
    xor bh, [0x3e82]
    call save1
    dec byte [PASS]
    jz Q134
    call setup
    jnc L134
Q134:
; case 135
    mov word [CUR], T + 8640
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov di, [bp]
    times 4 nop
    sbb ebx, ebx
    times 4 nop
    call save0
    call setup
    jmp L135
    times 15 nop
L135:
    mov di, [bp]
    sbb ebx, ebx
    call save1
    dec byte [PASS]
    jz Q135
    call setup
    jnc L135
Q135:
; case 136
    mov word [CUR], T + 8704
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov edi, [bp+si]
    times 4 nop
    mov ch, [0x287a]
    times 4 nop
    call save0
    call setup
    jmp L136
    times 2 nop
L136:
    mov edi, [bp+si]
    mov ch, [0x287a]
    call save1
    dec byte [PASS]
    jz Q136
    call setup
    jbe L136
Q136:
; case 137
    mov word [CUR], T + 8768
    mov byte [PASS], 4
    call setup
    times 4 nop
    xor bl, ch
    times 4 nop
    mov ch, bl
    times 4 nop
    call save0
    call setup
    jmp L137
    times 10 nop
L137:
    xor bl, ch
    mov ch, bl
    call save1
    dec byte [PASS]
    jz Q137
    call setup
    jc L137
Q137:
; case 138
    mov word [CUR], T + 8832
    mov byte [PASS], 4
    call setup
    times 4 nop
    sbb ch, dh
    times 4 nop
    adc cx, cx
    times 4 nop
    call save0
    call setup
    jmp L138
    times 4 nop
L138:
    sbb ch, dh
    adc cx, cx
    call save1
    dec byte [PASS]
    jz Q138
    call setup
    jnc L138
Q138:
; case 139
    mov word [CUR], T + 8896
    mov byte [PASS], 4
    call setup
    times 4 nop
    sbb si, ax
    times 4 nop
    push si
    times 4 nop
    call save0
    call setup
    jmp L139
    times 15 nop
L139:
    sbb si, ax
    push si
    call save1
    dec byte [PASS]
    jz Q139
    call setup
    jnc L139
Q139:
; case 140
    mov word [CUR], T + 8960
    mov byte [PASS], 4
    call setup
    times 4 nop
    sub ebp, ecx
    times 4 nop
    and ebp, 0xeadd11de
    times 4 nop
    call save0
    call setup
    jmp L140
    times 9 nop
L140:
    sub ebp, ecx
    and ebp, 0xeadd11de
    call save1
    dec byte [PASS]
    jz Q140
    call setup
    jmp L140
Q140:
; case 141
    mov word [CUR], T + 9024
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmp bl, 0x5b
    times 4 nop
    xchg ebx, [bx+si]
    times 4 nop
    call save0
    call setup
    jmp L141
    times 14 nop
L141:
    cmp bl, 0x5b
    xchg ebx, [bx+si]
    call save1
    dec byte [PASS]
    jz Q141
    call setup
    jmp L141
Q141:
; case 142
    mov word [CUR], T + 9088
    mov byte [PASS], 4
    call setup
    times 4 nop
    sbb dh, 0x34
    times 4 nop
    xadd eax, edi
    times 4 nop
    call save0
    call setup
    jmp L142
    times 11 nop
L142:
    sbb dh, 0x34
    xadd eax, edi
    call save1
    dec byte [PASS]
    jz Q142
    call setup
    jmp L142
Q142:
; case 143
    mov word [CUR], T + 9152
    mov byte [PASS], 4
    call setup
    times 4 nop
    or bp, 0x56
    times 4 nop
    sbb al, al
    times 4 nop
    call save0
    call setup
    jmp L143
    times 9 nop
L143:
    or bp, 0x56
    sbb al, al
    call save1
    dec byte [PASS]
    jz Q143
    call setup
    jmp L143
Q143:
; case 144
    mov word [CUR], T + 9216
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmp esi, 0x1
    times 4 nop
    xor [0x9de1], dl
    times 4 nop
    call save0
    call setup
    jmp L144
    times 7 nop
L144:
    cmp esi, 0x1
    xor [0x9de1], dl
    call save1
    dec byte [PASS]
    jz Q144
    call setup
    jnc L144
Q144:
; case 145
    mov word [CUR], T + 9280
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmp dl, [bx+di]
    times 4 nop
    or [di], dl
    times 4 nop
    call save0
    call setup
    jmp L145
    times 8 nop
L145:
    cmp dl, [bx+di]
    or [di], dl
    call save1
    dec byte [PASS]
    jz Q145
    call setup
    jnc L145
Q145:
; case 146
    mov word [CUR], T + 9344
    mov byte [PASS], 4
    call setup
    times 4 nop
    sbb ah, [0x8e14]
    times 4 nop
    imul eax, eax
    times 4 nop
    call save0
    call setup
    jmp L146
    times 13 nop
L146:
    sbb ah, [0x8e14]
    imul eax, eax
    call save1
    dec byte [PASS]
    jz Q146
    call setup
    jmp L146
Q146:
; case 147
    mov word [CUR], T + 9408
    mov byte [PASS], 4
    call setup
    times 4 nop
    adc dx, [bp+si]
    times 4 nop
    mov ebp, edx
    times 4 nop
    call save0
    call setup
    jmp L147
    times 1 nop
L147:
    adc dx, [bp+si]
    mov ebp, edx
    call save1
    dec byte [PASS]
    jz Q147
    call setup
    jnc L147
Q147:
; case 148
    mov word [CUR], T + 9472
    mov byte [PASS], 4
    call setup
    times 4 nop
    adc ebx, [bp+di]
    times 4 nop
    sbb ebx, ebx
    times 4 nop
    call save0
    call setup
    jmp L148
    times 4 nop
L148:
    adc ebx, [bp+di]
    sbb ebx, ebx
    call save1
    dec byte [PASS]
    jz Q148
    call setup
    jmp L148
Q148:
; case 149
    mov word [CUR], T + 9536
    mov byte [PASS], 4
    call setup
    times 4 nop
    shr cl, 25
    times 4 nop
    mov [bx+si-96], ch
    times 4 nop
    call save0
    call setup
    jmp L149
    times 13 nop
L149:
    shr cl, 25
    mov [bx+si-96], ch
    call save1
    dec byte [PASS]
    jz Q149
    call setup
    jnc L149
Q149:
; case 150
    mov word [CUR], T + 9600
    mov byte [PASS], 4
    call setup
    times 4 nop
    shl ah, 18
    times 4 nop
    lea bx, [0xe7bd]
    times 4 nop
    call save0
    call setup
    jmp L150
    times 1 nop
L150:
    shl ah, 18
    lea bx, [0xe7bd]
    call save1
    dec byte [PASS]
    jz Q150
    call setup
    jbe L150
Q150:
; case 151
    mov word [CUR], T + 9664
    mov byte [PASS], 4
    call setup
    times 4 nop
    ror bp, 8
    times 4 nop
    movzx dx, cl
    times 4 nop
    call save0
    call setup
    jmp L151
    times 0 nop
L151:
    ror bp, 8
    movzx dx, cl
    call save1
    dec byte [PASS]
    jz Q151
    call setup
    jbe L151
Q151:
; case 152
    mov word [CUR], T + 9728
    mov byte [PASS], 4
    call setup
    times 4 nop
    rol ebp, 1
    times 4 nop
    or ebp, ebp
    times 4 nop
    call save0
    call setup
    jmp L152
    times 2 nop
L152:
    rol ebp, 1
    or ebp, ebp
    call save1
    dec byte [PASS]
    jz Q152
    call setup
    jmp L152
Q152:
; case 153
    mov word [CUR], T + 9792
    mov byte [PASS], 4
    call setup
    times 4 nop
    rol dl, cl
    times 4 nop
    adc [0x512], edx
    times 4 nop
    call save0
    call setup
    jmp L153
    times 6 nop
L153:
    rol dl, cl
    adc [0x512], edx
    call save1
    dec byte [PASS]
    jz Q153
    call setup
    jmp L153
Q153:
; case 154
    mov word [CUR], T + 9856
    mov byte [PASS], 4
    call setup
    times 4 nop
    rol ah, cl
    times 4 nop
    mov [0x596c], dx
    times 4 nop
    call save0
    call setup
    jmp L154
    times 9 nop
L154:
    rol ah, cl
    mov [0x596c], dx
    call save1
    dec byte [PASS]
    jz Q154
    call setup
    jmp L154
Q154:
; case 155
    mov word [CUR], T + 9920
    mov byte [PASS], 4
    call setup
    times 4 nop
    shr bp, cl
    times 4 nop
    xor bp, 0x1
    times 4 nop
    call save0
    call setup
    jmp L155
    times 6 nop
L155:
    shr bp, cl
    xor bp, 0x1
    call save1
    dec byte [PASS]
    jz Q155
    call setup
    jmp L155
Q155:
; case 156
    mov word [CUR], T + 9984
    mov byte [PASS], 4
    call setup
    times 4 nop
    shl ebx, cl
    times 4 nop
    or dh, [0x8487]
    times 4 nop
    call save0
    call setup
    jmp L156
    times 4 nop
L156:
    shl ebx, cl
    or dh, [0x8487]
    call save1
    dec byte [PASS]
    jz Q156
    call setup
    jnc L156
Q156:
; case 157
    mov word [CUR], T + 10048
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov dl, dl
    times 4 nop
    mov edx, 0x86b3e5fa
    times 4 nop
    call save0
    call setup
    jmp L157
    times 12 nop
L157:
    mov dl, dl
    mov edx, 0x86b3e5fa
    call save1
    dec byte [PASS]
    jz Q157
    call setup
    jmp L157
Q157:
; case 158
    mov word [CUR], T + 10112
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov dl, dh
    times 4 nop
    inc edx
    times 4 nop
    call save0
    call setup
    jmp L158
    times 15 nop
L158:
    mov dl, dh
    inc edx
    call save1
    dec byte [PASS]
    jz Q158
    call setup
    jnc L158
Q158:
; case 159
    mov word [CUR], T + 10176
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov bx, bp
    times 4 nop
    dec bl
    times 4 nop
    call save0
    call setup
    jmp L159
    times 6 nop
L159:
    mov bx, bp
    dec bl
    call save1
    dec byte [PASS]
    jz Q159
    call setup
    jc L159
Q159:
; case 160
    mov word [CUR], T + 10240
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov eax, ebp
    times 4 nop
    aad
    times 4 nop
    call save0
    call setup
    jmp L160
    times 9 nop
L160:
    mov eax, ebp
    aad
    call save1
    dec byte [PASS]
    jz Q160
    call setup
    jc L160
Q160:
; case 161
    mov word [CUR], T + 10304
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov cl, 0x68
    times 4 nop
    rol bp, cl
    times 4 nop
    call save0
    call setup
    jmp L161
    times 1 nop
L161:
    mov cl, 0x68
    rol bp, cl
    call save1
    dec byte [PASS]
    jz Q161
    call setup
    jnc L161
Q161:
; case 162
    mov word [CUR], T + 10368
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov dh, 0x4c
    times 4 nop
    cmpxchg dx, bp
    times 4 nop
    call save0
    call setup
    jmp L162
    times 11 nop
L162:
    mov dh, 0x4c
    cmpxchg dx, bp
    call save1
    dec byte [PASS]
    jz Q162
    call setup
    jnc L162
Q162:
; case 163
    mov word [CUR], T + 10432
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov bp, 0x7b48
    times 4 nop
    setbe bl
    times 4 nop
    call save0
    call setup
    jmp L163
    times 11 nop
L163:
    mov bp, 0x7b48
    setbe bl
    call save1
    dec byte [PASS]
    jz Q163
    call setup
    jc L163
Q163:
; case 164
    mov word [CUR], T + 10496
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov ebp, 0x814a4f2a
    times 4 nop
    xchg dl, [0x25a0]
    times 4 nop
    call save0
    call setup
    jmp L164
    times 15 nop
L164:
    mov ebp, 0x814a4f2a
    xchg dl, [0x25a0]
    call save1
    dec byte [PASS]
    jz Q164
    call setup
    jnc L164
Q164:
; case 165
    mov word [CUR], T + 10560
    mov byte [PASS], 4
    call setup
    times 4 nop
    inc cl
    times 4 nop
    movsd
    times 4 nop
    call save0
    call setup
    jmp L165
    times 5 nop
L165:
    inc cl
    movsd
    call save1
    dec byte [PASS]
    jz Q165
    call setup
    jmp L165
Q165:
; case 166
    mov word [CUR], T + 10624
    mov byte [PASS], 4
    call setup
    times 4 nop
    dec ah
    times 4 nop
    dec al
    times 4 nop
    call save0
    call setup
    jmp L166
    times 11 nop
L166:
    dec ah
    dec al
    call save1
    dec byte [PASS]
    jz Q166
    call setup
    jnc L166
Q166:
; case 167
    mov word [CUR], T + 10688
    mov byte [PASS], 4
    call setup
    times 4 nop
    inc bx
    times 4 nop
    ror eax, 1
    times 4 nop
    call save0
    call setup
    jmp L167
    times 0 nop
L167:
    inc bx
    ror eax, 1
    call save1
    dec byte [PASS]
    jz Q167
    call setup
    jnc L167
Q167:
; case 168
    mov word [CUR], T + 10752
    mov byte [PASS], 4
    call setup
    times 4 nop
    dec edi
    times 4 nop
    add [0x4b84], edi
    times 4 nop
    call save0
    call setup
    jmp L168
    times 11 nop
L168:
    dec edi
    add [0x4b84], edi
    call save1
    dec byte [PASS]
    jz Q168
    call setup
    jmp L168
Q168:
; case 169
    mov word [CUR], T + 10816
    mov byte [PASS], 4
    call setup
    times 4 nop
    neg bl
    times 4 nop
    shr word [bx+si], cl
    times 4 nop
    call save0
    call setup
    jmp L169
    times 15 nop
L169:
    neg bl
    shr word [bx+si], cl
    call save1
    dec byte [PASS]
    jz Q169
    call setup
    jnc L169
Q169:
; case 170
    mov word [CUR], T + 10880
    mov byte [PASS], 4
    call setup
    times 4 nop
    not bh
    times 4 nop
    bsf esi, ebx
    times 4 nop
    call save0
    call setup
    jmp L170
    times 14 nop
L170:
    not bh
    bsf esi, ebx
    call save1
    dec byte [PASS]
    jz Q170
    call setup
    jnc L170
Q170:
; case 171
    mov word [CUR], T + 10944
    mov byte [PASS], 4
    call setup
    times 4 nop
    neg di
    times 4 nop
    xor di, 0x7f
    times 4 nop
    call save0
    call setup
    jmp L171
    times 15 nop
L171:
    neg di
    xor di, 0x7f
    call save1
    dec byte [PASS]
    jz Q171
    call setup
    jnc L171
Q171:
; case 172
    mov word [CUR], T + 11008
    mov byte [PASS], 4
    call setup
    times 4 nop
    neg ebp
    times 4 nop
    mov di, 0xe654
    times 4 nop
    call save0
    call setup
    jmp L172
    times 10 nop
L172:
    neg ebp
    mov di, 0xe654
    call save1
    dec byte [PASS]
    jz Q172
    call setup
    jmp L172
Q172:
; case 173
    mov word [CUR], T + 11072
    mov byte [PASS], 4
    call setup
    times 4 nop
    sbb bl, bl
    times 4 nop
    mov [0x858a], di
    times 4 nop
    call save0
    call setup
    jmp L173
    times 6 nop
L173:
    sbb bl, bl
    mov [0x858a], di
    call save1
    dec byte [PASS]
    jz Q173
    call setup
    jc L173
Q173:
; case 174
    mov word [CUR], T + 11136
    mov byte [PASS], 4
    call setup
    times 4 nop
    sbb ah, ah
    times 4 nop
    lodsd
    times 4 nop
    call save0
    call setup
    jmp L174
    times 2 nop
L174:
    sbb ah, ah
    lodsd
    call save1
    dec byte [PASS]
    jz Q174
    call setup
    jnc L174
Q174:
; case 175
    mov word [CUR], T + 11200
    mov byte [PASS], 4
    call setup
    times 4 nop
    sbb cx, cx
    times 4 nop
    lea bp, [0x43c4]
    times 4 nop
    call save0
    call setup
    jmp L175
    times 11 nop
L175:
    sbb cx, cx
    lea bp, [0x43c4]
    call save1
    dec byte [PASS]
    jz Q175
    call setup
    jnc L175
Q175:
; case 176
    mov word [CUR], T + 11264
    mov byte [PASS], 4
    call setup
    times 4 nop
    sbb edi, edi
    times 4 nop
    not eax
    times 4 nop
    call save0
    call setup
    jmp L176
    times 13 nop
L176:
    sbb edi, edi
    not eax
    call save1
    dec byte [PASS]
    jz Q176
    call setup
    jc L176
Q176:
; case 177
    mov word [CUR], T + 11328
    mov byte [PASS], 4
    call setup
    times 4 nop
    shld cx, di, 10
    times 4 nop
    push cx
    times 4 nop
    call save0
    call setup
    jmp L177
    times 9 nop
L177:
    shld cx, di, 10
    push cx
    call save1
    dec byte [PASS]
    jz Q177
    call setup
    jmp L177
Q177:
; case 178
    mov word [CUR], T + 11392
    mov byte [PASS], 4
    call setup
    times 4 nop
    and [bx+di], cx
    times 4 nop
    xchg dl, [bx+di+0xf716]
    times 4 nop
    call save0
    call setup
    jmp L178
    times 8 nop
L178:
    and [bx+di], cx
    xchg dl, [bx+di+0xf716]
    call save1
    dec byte [PASS]
    jz Q178
    call setup
    jbe L178
Q178:
; case 179
    mov word [CUR], T + 11456
    mov byte [PASS], 4
    call setup
    times 4 nop
    bswap edi
    times 4 nop
    dec di
    times 4 nop
    call save0
    call setup
    jmp L179
    times 9 nop
L179:
    bswap edi
    dec di
    call save1
    dec byte [PASS]
    jz Q179
    call setup
    jmp L179
Q179:
; case 180
    mov word [CUR], T + 11520
    mov byte [PASS], 4
    call setup
    times 4 nop
    sar si, cl
    times 4 nop
    movzx edi, word [bx+si+0xcbee]
    times 4 nop
    call save0
    call setup
    jmp L180
    times 9 nop
L180:
    sar si, cl
    movzx edi, word [bx+si+0xcbee]
    call save1
    dec byte [PASS]
    jz Q180
    call setup
    jmp L180
Q180:
; case 181
    mov word [CUR], T + 11584
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov [0x1360], al
    times 4 nop
    movsb
    times 4 nop
    call save0
    call setup
    jmp L181
    times 11 nop
L181:
    mov [0x1360], al
    movsb
    call save1
    dec byte [PASS]
    jz Q181
    call setup
    jmp L181
Q181:
; case 182
    mov word [CUR], T + 11648
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov [bp+di], ah
    times 4 nop
    not ebp
    times 4 nop
    call save0
    call setup
    jmp L182
    times 7 nop
L182:
    mov [bp+di], ah
    not ebp
    call save1
    dec byte [PASS]
    jz Q182
    call setup
    jnc L182
Q182:
; case 183
    mov word [CUR], T + 11712
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov [0xb250], dx
    times 4 nop
    sahf
    times 4 nop
    call save0
    call setup
    jmp L183
    times 15 nop
L183:
    mov [0xb250], dx
    sahf
    call save1
    dec byte [PASS]
    jz Q183
    call setup
    jnc L183
Q183:
; case 184
    mov word [CUR], T + 11776
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov [0x8488], esi
    times 4 nop
    xor bp, di
    times 4 nop
    call save0
    call setup
    jmp L184
    times 10 nop
L184:
    mov [0x8488], esi
    xor bp, di
    call save1
    dec byte [PASS]
    jz Q184
    call setup
    jc L184
Q184:
; case 185
    mov word [CUR], T + 11840
    mov byte [PASS], 4
    call setup
    times 4 nop
    xchg dl, al
    times 4 nop
    cmpxchg edx, esi
    times 4 nop
    call save0
    call setup
    jmp L185
    times 1 nop
L185:
    xchg dl, al
    cmpxchg edx, esi
    call save1
    dec byte [PASS]
    jz Q185
    call setup
    jnc L185
Q185:
; case 186
    mov word [CUR], T + 11904
    mov byte [PASS], 4
    call setup
    times 4 nop
    xchg cx, ax
    times 4 nop
    shrd cx, si, 10
    times 4 nop
    call save0
    call setup
    jmp L186
    times 1 nop
L186:
    xchg cx, ax
    shrd cx, si, 10
    call save1
    dec byte [PASS]
    jz Q186
    call setup
    jnc L186
Q186:
; case 187
    mov word [CUR], T + 11968
    mov byte [PASS], 4
    call setup
    times 4 nop
    xchg ebx, ecx
    times 4 nop
    sbb ax, ax
    times 4 nop
    call save0
    call setup
    jmp L187
    times 4 nop
L187:
    xchg ebx, ecx
    sbb ax, ax
    call save1
    dec byte [PASS]
    jz Q187
    call setup
    jnc L187
Q187:
; case 188
    mov word [CUR], T + 12032
    mov byte [PASS], 4
    call setup
    times 4 nop
    adc bl, bl
    times 4 nop
    shrd bp, dx, 14
    times 4 nop
    call save0
    call setup
    jmp L188
    times 14 nop
L188:
    adc bl, bl
    shrd bp, dx, 14
    call save1
    dec byte [PASS]
    jz Q188
    call setup
    jmp L188
Q188:
; case 189
    mov word [CUR], T + 12096
    mov byte [PASS], 4
    call setup
    times 4 nop
    adc cx, bx
    times 4 nop
    setnc cl
    times 4 nop
    call save0
    call setup
    jmp L189
    times 13 nop
L189:
    adc cx, bx
    setnc cl
    call save1
    dec byte [PASS]
    jz Q189
    call setup
    jc L189
Q189:
; case 190
    mov word [CUR], T + 12160
    mov byte [PASS], 4
    call setup
    times 4 nop
    sbb ebp, ebp
    times 4 nop
    bt ebp, ebp
    times 4 nop
    call save0
    call setup
    jmp L190
    times 15 nop
L190:
    sbb ebp, ebp
    bt ebp, ebp
    call save1
    dec byte [PASS]
    jz Q190
    call setup
    jmp L190
Q190:
; case 191
    mov word [CUR], T + 12224
    mov byte [PASS], 4
    call setup
    times 4 nop
    xchg bl, [0x3a03]
    times 4 nop
    mov ebx, ebx
    times 4 nop
    call save0
    call setup
    jmp L191
    times 15 nop
L191:
    xchg bl, [0x3a03]
    mov ebx, ebx
    call save1
    dec byte [PASS]
    jz Q191
    call setup
    jnc L191
Q191:
; case 192
    mov word [CUR], T + 12288
    mov byte [PASS], 4
    call setup
    times 4 nop
    xchg cx, [0x7bb2]
    times 4 nop
    neg bh
    times 4 nop
    call save0
    call setup
    jmp L192
    times 13 nop
L192:
    xchg cx, [0x7bb2]
    neg bh
    call save1
    dec byte [PASS]
    jz Q192
    call setup
    jmp L192
Q192:
; case 193
    mov word [CUR], T + 12352
    mov byte [PASS], 4
    call setup
    times 4 nop
    xchg ebx, [0xde98]
    times 4 nop
    mov edi, [0x4aed]
    times 4 nop
    call save0
    call setup
    jmp L193
    times 5 nop
L193:
    xchg ebx, [0xde98]
    mov edi, [0x4aed]
    call save1
    dec byte [PASS]
    jz Q193
    call setup
    jnc L193
Q193:
; case 194
    mov word [CUR], T + 12416
    mov byte [PASS], 4
    call setup
    times 4 nop
    xor [0x22fa], bl
    times 4 nop
    mov word [di+0x71d9], 0xb96e
    times 4 nop
    call save0
    call setup
    jmp L194
    times 8 nop
L194:
    xor [0x22fa], bl
    mov word [di+0x71d9], 0xb96e
    call save1
    dec byte [PASS]
    jz Q194
    call setup
    jmp L194
Q194:
; case 195
    mov word [CUR], T + 12480
    mov byte [PASS], 4
    call setup
    times 4 nop
    or [bp+72], bp
    times 4 nop
    bswap esi
    times 4 nop
    call save0
    call setup
    jmp L195
    times 11 nop
L195:
    or [bp+72], bp
    bswap esi
    call save1
    dec byte [PASS]
    jz Q195
    call setup
    jmp L195
Q195:
; case 196
    mov word [CUR], T + 12544
    mov byte [PASS], 4
    call setup
    times 4 nop
    sub [0xd244], esi
    times 4 nop
    imul edi
    times 4 nop
    call save0
    call setup
    jmp L196
    times 5 nop
L196:
    sub [0xd244], esi
    imul edi
    call save1
    dec byte [PASS]
    jz Q196
    call setup
    jmp L196
Q196:
; case 197
    mov word [CUR], T + 12608
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov [0xc9a], cl
    times 4 nop
    cmp dl, ah
    times 4 nop
    call save0
    call setup
    jmp L197
    times 8 nop
L197:
    mov [0xc9a], cl
    cmp dl, ah
    call save1
    dec byte [PASS]
    jz Q197
    call setup
    jnc L197
Q197:
; case 198
    mov word [CUR], T + 12672
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov [bp], bx
    times 4 nop
    add [0x4fb1], cl
    times 4 nop
    call save0
    call setup
    jmp L198
    times 6 nop
L198:
    mov [bp], bx
    add [0x4fb1], cl
    call save1
    dec byte [PASS]
    jz Q198
    call setup
    jbe L198
Q198:
; case 199
    mov word [CUR], T + 12736
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov [0x56dc], ecx
    times 4 nop
    aad 98
    times 4 nop
    call save0
    call setup
    jmp L199
    times 3 nop
L199:
    mov [0x56dc], ecx
    aad 98
    call save1
    dec byte [PASS]
    jz Q199
    call setup
    jmp L199
Q199:
; case 200
    mov word [CUR], T + 12800
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov byte [0x785c], 0xb8
    times 4 nop
    cdq
    times 4 nop
    call save0
    call setup
    jmp L200
    times 1 nop
L200:
    mov byte [0x785c], 0xb8
    cdq
    call save1
    dec byte [PASS]
    jz Q200
    call setup
    jmp L200
Q200:
; case 201
    mov word [CUR], T + 12864
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov word [0x492e], 0x8ee4
    times 4 nop
    adc edx, 0x7f
    times 4 nop
    call save0
    call setup
    jmp L201
    times 9 nop
L201:
    mov word [0x492e], 0x8ee4
    adc edx, 0x7f
    call save1
    dec byte [PASS]
    jz Q201
    call setup
    jnc L201
Q201:
; case 202
    mov word [CUR], T + 12928
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov dword [0x5104], 0xdc9fd613
    times 4 nop
    shl bp, 2
    times 4 nop
    call save0
    call setup
    jmp L202
    times 14 nop
L202:
    mov dword [0x5104], 0xdc9fd613
    shl bp, 2
    call save1
    dec byte [PASS]
    jz Q202
    call setup
    jbe L202
Q202:
; case 203
    mov word [CUR], T + 12992
    mov byte [PASS], 4
    call setup
    times 4 nop
    and [0x4aa8], dl
    times 4 nop
    shl dh, cl
    times 4 nop
    call save0
    call setup
    jmp L203
    times 1 nop
L203:
    and [0x4aa8], dl
    shl dh, cl
    call save1
    dec byte [PASS]
    jz Q203
    call setup
    jnc L203
Q203:
; case 204
    mov word [CUR], T + 13056
    mov byte [PASS], 4
    call setup
    times 4 nop
    or [bx+si], dx
    times 4 nop
    adc ch, cl
    times 4 nop
    call save0
    call setup
    jmp L204
    times 14 nop
L204:
    or [bx+si], dx
    adc ch, cl
    call save1
    dec byte [PASS]
    jz Q204
    call setup
    jc L204
Q204:
; case 205
    mov word [CUR], T + 13120
    mov byte [PASS], 4
    call setup
    times 4 nop
    add [0xd2a8], ecx
    times 4 nop
    movzx edx, cl
    times 4 nop
    call save0
    call setup
    jmp L205
    times 8 nop
L205:
    add [0xd2a8], ecx
    movzx edx, cl
    call save1
    dec byte [PASS]
    jz Q205
    call setup
    jbe L205
Q205:
; case 206
    mov word [CUR], T + 13184
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmp byte [bp+di], 0x50
    times 4 nop
    neg ah
    times 4 nop
    call save0
    call setup
    jmp L206
    times 12 nop
L206:
    cmp byte [bp+di], 0x50
    neg ah
    call save1
    dec byte [PASS]
    jz Q206
    call setup
    jmp L206
Q206:
; case 207
    mov word [CUR], T + 13248
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmp word [0x19da], 0x4f
    times 4 nop
    cmp dl, [bx+si]
    times 4 nop
    call save0
    call setup
    jmp L207
    times 4 nop
L207:
    cmp word [0x19da], 0x4f
    cmp dl, [bx+si]
    call save1
    dec byte [PASS]
    jz Q207
    call setup
    jnc L207
Q207:
; case 208
    mov word [CUR], T + 13312
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmp dword [di], 0x8
    times 4 nop
    xchg bp, [di-57]
    times 4 nop
    call save0
    call setup
    jmp L208
    times 15 nop
L208:
    cmp dword [di], 0x8
    xchg bp, [di-57]
    call save1
    dec byte [PASS]
    jz Q208
    call setup
    jmp L208
Q208:
; case 209
    mov word [CUR], T + 13376
    mov byte [PASS], 4
    call setup
    times 4 nop
    shr byte [bx+0xd66f], cl
    times 4 nop
    mov eax, [0x8624]
    times 4 nop
    call save0
    call setup
    jmp L209
    times 12 nop
L209:
    shr byte [bx+0xd66f], cl
    mov eax, [0x8624]
    call save1
    dec byte [PASS]
    jz Q209
    call setup
    jc L209
Q209:
; case 210
    mov word [CUR], T + 13440
    mov byte [PASS], 4
    call setup
    times 4 nop
    shr word [0x792], cl
    times 4 nop
    rcl eax, cl
    times 4 nop
    call save0
    call setup
    jmp L210
    times 4 nop
L210:
    shr word [0x792], cl
    rcl eax, cl
    call save1
    dec byte [PASS]
    jz Q210
    call setup
    jnc L210
Q210:
; case 211
    mov word [CUR], T + 13504
    mov byte [PASS], 4
    call setup
    times 4 nop
    shr dword [si], cl
    times 4 nop
    add [bp+si], edi
    times 4 nop
    call save0
    call setup
    jmp L211
    times 7 nop
L211:
    shr dword [si], cl
    add [bp+si], edi
    call save1
    dec byte [PASS]
    jz Q211
    call setup
    jnc L211
Q211:
; case 212
    mov word [CUR], T + 13568
    mov byte [PASS], 4
    call setup
    times 4 nop
    lodsd
    times 4 nop
    lodsd
    times 4 nop
    call save0
    call setup
    jmp L212
    times 6 nop
L212:
    lodsd
    lodsd
    call save1
    dec byte [PASS]
    jz Q212
    call setup
    jnc L212
Q212:
; case 213
    mov word [CUR], T + 13632
    mov byte [PASS], 4
    call setup
    times 4 nop
    sbb cl, dh
    times 4 nop
    bts edx, edx
    times 4 nop
    call save0
    call setup
    jmp L213
    times 14 nop
L213:
    sbb cl, dh
    bts edx, edx
    call save1
    dec byte [PASS]
    jz Q213
    call setup
    jmp L213
Q213:
; case 214
    mov word [CUR], T + 13696
    mov byte [PASS], 4
    call setup
    times 4 nop
    xlatb
    times 4 nop
    dec eax
    times 4 nop
    call save0
    call setup
    jmp L214
    times 14 nop
L214:
    xlatb
    dec eax
    call save1
    dec byte [PASS]
    jz Q214
    call setup
    jnc L214
Q214:
; case 215
    mov word [CUR], T + 13760
    mov byte [PASS], 4
    call setup
    times 4 nop
    mul cl
    times 4 nop
    cmpxchg ah, al
    times 4 nop
    call save0
    call setup
    jmp L215
    times 10 nop
L215:
    mul cl
    cmpxchg ah, al
    call save1
    dec byte [PASS]
    jz Q215
    call setup
    jmp L215
Q215:
; case 216
    mov word [CUR], T + 13824
    mov byte [PASS], 4
    call setup
    times 4 nop
    mul bx
    times 4 nop
    dec ebp
    times 4 nop
    call save0
    call setup
    jmp L216
    times 12 nop
L216:
    mul bx
    dec ebp
    call save1
    dec byte [PASS]
    jz Q216
    call setup
    jc L216
Q216:
; case 217
    mov word [CUR], T + 13888
    mov byte [PASS], 4
    call setup
    times 4 nop
    mul edi
    times 4 nop
    xchg al, cl
    times 4 nop
    call save0
    call setup
    jmp L217
    times 11 nop
L217:
    mul edi
    xchg al, cl
    call save1
    dec byte [PASS]
    jz Q217
    call setup
    jmp L217
Q217:
; case 218
    mov word [CUR], T + 13952
    mov byte [PASS], 4
    call setup
    times 4 nop
    rcr bl, 3
    times 4 nop
    mov ch, cl
    times 4 nop
    call save0
    call setup
    jmp L218
    times 7 nop
L218:
    rcr bl, 3
    mov ch, cl
    call save1
    dec byte [PASS]
    jz Q218
    call setup
    jnc L218
Q218:
; case 219
    mov word [CUR], T + 14016
    mov byte [PASS], 4
    call setup
    times 4 nop
    rcr cx, cl
    times 4 nop
    sbb ch, [bp+di]
    times 4 nop
    call save0
    call setup
    jmp L219
    times 10 nop
L219:
    rcr cx, cl
    sbb ch, [bp+di]
    call save1
    dec byte [PASS]
    jz Q219
    call setup
    jnc L219
Q219:
; case 220
    mov word [CUR], T + 14080
    mov byte [PASS], 4
    call setup
    times 4 nop
    rcl ebp, 3
    times 4 nop
    movsd
    times 4 nop
    call save0
    call setup
    jmp L220
    times 4 nop
L220:
    rcl ebp, 3
    movsd
    call save1
    dec byte [PASS]
    jz Q220
    call setup
    jc L220
Q220:
; case 221
    mov word [CUR], T + 14144
    mov byte [PASS], 4
    call setup
    times 4 nop
    movzx ecx, byte [si]
    times 4 nop
    imul cl
    times 4 nop
    call save0
    call setup
    jmp L221
    times 0 nop
L221:
    movzx ecx, byte [si]
    imul cl
    call save1
    dec byte [PASS]
    jz Q221
    call setup
    jmp L221
Q221:
; case 222
    mov word [CUR], T + 14208
    mov byte [PASS], 4
    call setup
    times 4 nop
    movzx esi, word [bx+si]
    times 4 nop
    adc [bp+si], esi
    times 4 nop
    call save0
    call setup
    jmp L222
    times 3 nop
L222:
    movzx esi, word [bx+si]
    adc [bp+si], esi
    call save1
    dec byte [PASS]
    jz Q222
    call setup
    jmp L222
Q222:
; case 223
    mov word [CUR], T + 14272
    mov byte [PASS], 4
    call setup
    times 4 nop
    movsx ebp, byte [bx+si]
    times 4 nop
    movsx ebx, ch
    times 4 nop
    call save0
    call setup
    jmp L223
    times 13 nop
L223:
    movsx ebp, byte [bx+si]
    movsx ebx, ch
    call save1
    dec byte [PASS]
    jz Q223
    call setup
    jnc L223
Q223:
; case 224
    mov word [CUR], T + 14336
    mov byte [PASS], 4
    call setup
    times 4 nop
    movsx edx, word [bx+di+114]
    times 4 nop
    sar dh, cl
    times 4 nop
    call save0
    call setup
    jmp L224
    times 15 nop
L224:
    movsx edx, word [bx+di+114]
    sar dh, cl
    call save1
    dec byte [PASS]
    jz Q224
    call setup
    jnc L224
Q224:
; case 225
    mov word [CUR], T + 14400
    mov byte [PASS], 4
    call setup
    times 4 nop
    movsx ebp, dl
    times 4 nop
    adc bl, bl
    times 4 nop
    call save0
    call setup
    jmp L225
    times 4 nop
L225:
    movsx ebp, dl
    adc bl, bl
    call save1
    dec byte [PASS]
    jz Q225
    call setup
    jbe L225
Q225:
; case 226
    mov word [CUR], T + 14464
    mov byte [PASS], 4
    call setup
    times 4 nop
    movzx edx, cx
    times 4 nop
    lea dx, [0xb8e7]
    times 4 nop
    call save0
    call setup
    jmp L226
    times 3 nop
L226:
    movzx edx, cx
    lea dx, [0xb8e7]
    call save1
    dec byte [PASS]
    jz Q226
    call setup
    jmp L226
Q226:
; case 227
    mov word [CUR], T + 14528
    mov byte [PASS], 4
    call setup
    times 4 nop
    movsx di, ch
    times 4 nop
    lea ax, [di+91]
    times 4 nop
    call save0
    call setup
    jmp L227
    times 14 nop
L227:
    movsx di, ch
    lea ax, [di+91]
    call save1
    dec byte [PASS]
    jz Q227
    call setup
    jbe L227
Q227:
; case 228
    mov word [CUR], T + 14592
    mov byte [PASS], 4
    call setup
    times 4 nop
    shld dx, si, 11
    times 4 nop
    movzx edx, word [bx+si]
    times 4 nop
    call save0
    call setup
    jmp L228
    times 0 nop
L228:
    shld dx, si, 11
    movzx edx, word [bx+si]
    call save1
    dec byte [PASS]
    jz Q228
    call setup
    jc L228
Q228:
; case 229
    mov word [CUR], T + 14656
    mov byte [PASS], 4
    call setup
    times 4 nop
    shld esi, edx, 6
    times 4 nop
    salc
    times 4 nop
    call save0
    call setup
    jmp L229
    times 5 nop
L229:
    shld esi, edx, 6
    salc
    call save1
    dec byte [PASS]
    jz Q229
    call setup
    jbe L229
Q229:
; case 230
    mov word [CUR], T + 14720
    mov byte [PASS], 4
    call setup
    times 4 nop
    imul dx, bp
    times 4 nop
    lodsd
    times 4 nop
    call save0
    call setup
    jmp L230
    times 9 nop
L230:
    imul dx, bp
    lodsd
    call save1
    dec byte [PASS]
    jz Q230
    call setup
    jc L230
Q230:
; case 231
    mov word [CUR], T + 14784
    mov byte [PASS], 4
    call setup
    times 4 nop
    imul ebp, edi
    times 4 nop
    cmp esi, ebp
    times 4 nop
    call save0
    call setup
    jmp L231
    times 5 nop
L231:
    imul ebp, edi
    cmp esi, ebp
    call save1
    dec byte [PASS]
    jz Q231
    call setup
    jmp L231
Q231:
; case 232
    mov word [CUR], T + 14848
    mov byte [PASS], 4
    call setup
    times 4 nop
    bt cx, bx
    times 4 nop
    mov cl, 0x8
    times 4 nop
    call save0
    call setup
    jmp L232
    times 5 nop
L232:
    bt cx, bx
    mov cl, 0x8
    call save1
    dec byte [PASS]
    jz Q232
    call setup
    jmp L232
Q232:
; case 233
    mov word [CUR], T + 14912
    mov byte [PASS], 4
    call setup
    times 4 nop
    btc ecx, edx
    times 4 nop
    cmpxchg dl, ah
    times 4 nop
    call save0
    call setup
    jmp L233
    times 13 nop
L233:
    btc ecx, edx
    cmpxchg dl, ah
    call save1
    dec byte [PASS]
    jz Q233
    call setup
    jbe L233
Q233:
; case 234
    mov word [CUR], T + 14976
    mov byte [PASS], 4
    call setup
    times 4 nop
    bsf edx, ebp
    times 4 nop
    neg edx
    times 4 nop
    call save0
    call setup
    jmp L234
    times 10 nop
L234:
    bsf edx, ebp
    neg edx
    call save1
    dec byte [PASS]
    jz Q234
    call setup
    jnc L234
Q234:
; case 235
    mov word [CUR], T + 15040
    mov byte [PASS], 4
    call setup
    times 4 nop
    setz bl
    times 4 nop
    dec esi
    times 4 nop
    call save0
    call setup
    jmp L235
    times 4 nop
L235:
    setz bl
    dec esi
    call save1
    dec byte [PASS]
    jz Q235
    call setup
    jbe L235
Q235:
; case 236
    mov word [CUR], T + 15104
    mov byte [PASS], 4
    call setup
    times 4 nop
    setnc ch
    times 4 nop
    movsx ax, dl
    times 4 nop
    call save0
    call setup
    jmp L236
    times 6 nop
L236:
    setnc ch
    movsx ax, dl
    call save1
    dec byte [PASS]
    jz Q236
    call setup
    jmp L236
Q236:
; case 237
    mov word [CUR], T + 15168
    mov byte [PASS], 4
    call setup
    times 4 nop
    lea ax, [0xeae7]
    times 4 nop
    and [0x5370], ax
    times 4 nop
    call save0
    call setup
    jmp L237
    times 7 nop
L237:
    lea ax, [0xeae7]
    and [0x5370], ax
    call save1
    dec byte [PASS]
    jz Q237
    call setup
    jbe L237
Q237:
; case 238
    mov word [CUR], T + 15232
    mov byte [PASS], 4
    call setup
    times 4 nop
    bswap ebp
    times 4 nop
    adc word [bp+32], 0x0
    times 4 nop
    call save0
    call setup
    jmp L238
    times 3 nop
L238:
    bswap ebp
    adc word [bp+32], 0x0
    call save1
    dec byte [PASS]
    jz Q238
    call setup
    jnc L238
Q238:
; case 239
    mov word [CUR], T + 15296
    mov byte [PASS], 4
    call setup
    times 4 nop
    cwd
    times 4 nop
    push cx
    times 4 nop
    call save0
    call setup
    jmp L239
    times 12 nop
L239:
    cwd
    push cx
    call save1
    dec byte [PASS]
    jz Q239
    call setup
    jnc L239
Q239:
; case 240
    mov word [CUR], T + 15360
    mov byte [PASS], 4
    call setup
    times 4 nop
    jnc short $+3
    inc si
    times 4 nop
    shrd si, dx, 9
    times 4 nop
    call save0
    call setup
    jmp L240
    times 8 nop
L240:
    jnc short $+3
    inc si
    shrd si, dx, 9
    call save1
    dec byte [PASS]
    jz Q240
    call setup
    jmp L240
Q240:
; case 241
    mov word [CUR], T + 15424
    mov byte [PASS], 4
    call setup
    times 4 nop
    push bx
    times 4 nop
    xor dx, [0x727e]
    times 4 nop
    call save0
    call setup
    jmp L241
    times 12 nop
L241:
    push bx
    xor dx, [0x727e]
    call save1
    dec byte [PASS]
    jz Q241
    call setup
    jnc L241
Q241:
; case 242
    mov word [CUR], T + 15488
    mov byte [PASS], 4
    call setup
    times 4 nop
    push word [0xace6]
    times 4 nop
    mov edi, [0xa7ec]
    times 4 nop
    call save0
    call setup
    jmp L242
    times 8 nop
L242:
    push word [0xace6]
    mov edi, [0xa7ec]
    call save1
    dec byte [PASS]
    jz Q242
    call setup
    jbe L242
Q242:
; case 243
    mov word [CUR], T + 15552
    mov byte [PASS], 4
    call setup
    times 4 nop
    pop si
    times 4 nop
    mov esi, 0xcd82b931
    times 4 nop
    call save0
    call setup
    jmp L243
    times 3 nop
L243:
    pop si
    mov esi, 0xcd82b931
    call save1
    dec byte [PASS]
    jz Q243
    call setup
    jbe L243
Q243:
; case 244
    mov word [CUR], T + 15616
    mov byte [PASS], 4
    call setup
    times 4 nop
    xlatb
    times 4 nop
    imul edx, edx
    times 4 nop
    call save0
    call setup
    jmp L244
    times 3 nop
L244:
    xlatb
    imul edx, edx
    call save1
    dec byte [PASS]
    jz Q244
    call setup
    jnc L244
Q244:
; case 245
    mov word [CUR], T + 15680
    mov byte [PASS], 4
    call setup
    times 4 nop
    salc
    times 4 nop
    adc eax, 0x73
    times 4 nop
    call save0
    call setup
    jmp L245
    times 13 nop
L245:
    salc
    adc eax, 0x73
    call save1
    dec byte [PASS]
    jz Q245
    call setup
    jnc L245
Q245:
; case 246
    mov word [CUR], T + 15744
    mov byte [PASS], 4
    call setup
    times 4 nop
    aam
    times 4 nop
    dec eax
    times 4 nop
    call save0
    call setup
    jmp L246
    times 0 nop
L246:
    aam
    dec eax
    call save1
    dec byte [PASS]
    jz Q246
    call setup
    jbe L246
Q246:
; case 247
    mov word [CUR], T + 15808
    mov byte [PASS], 4
    call setup
    times 4 nop
    aad 65
    times 4 nop
    xchg dl, ah
    times 4 nop
    call save0
    call setup
    jmp L247
    times 3 nop
L247:
    aad 65
    xchg dl, ah
    call save1
    dec byte [PASS]
    jz Q247
    call setup
    jbe L247
Q247:
; case 248
    mov word [CUR], T + 15872
    mov byte [PASS], 4
    call setup
    times 4 nop
    lahf
    times 4 nop
    mov eax, [0xbec8]
    times 4 nop
    call save0
    call setup
    jmp L248
    times 10 nop
L248:
    lahf
    mov eax, [0xbec8]
    call save1
    dec byte [PASS]
    jz Q248
    call setup
    jnc L248
Q248:
; case 249
    mov word [CUR], T + 15936
    mov byte [PASS], 4
    call setup
    times 4 nop
    sahf
    times 4 nop
    xlatb
    times 4 nop
    call save0
    call setup
    jmp L249
    times 7 nop
L249:
    sahf
    xlatb
    call save1
    dec byte [PASS]
    jz Q249
    call setup
    jmp L249
Q249:
; case 250
    mov word [CUR], T + 16000
    mov byte [PASS], 4
    call setup
    times 4 nop
    daa
    times 4 nop
    shrd ax, si, 1
    times 4 nop
    call save0
    call setup
    jmp L250
    times 14 nop
L250:
    daa
    shrd ax, si, 1
    call save1
    dec byte [PASS]
    jz Q250
    call setup
    jbe L250
Q250:
; case 251
    mov word [CUR], T + 16064
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmc
    times 4 nop
    neg ebx
    times 4 nop
    call save0
    call setup
    jmp L251
    times 5 nop
L251:
    cmc
    neg ebx
    call save1
    dec byte [PASS]
    jz Q251
    call setup
    jnc L251
Q251:
; case 252
    mov word [CUR], T + 16128
    mov byte [PASS], 4
    call setup
    times 4 nop
    xadd dl, dh
    times 4 nop
    bsr ebp, edx
    times 4 nop
    call save0
    call setup
    jmp L252
    times 10 nop
L252:
    xadd dl, dh
    bsr ebp, edx
    call save1
    dec byte [PASS]
    jz Q252
    call setup
    jnc L252
Q252:
; case 253
    mov word [CUR], T + 16192
    mov byte [PASS], 4
    call setup
    times 4 nop
    xadd dh, ch
    times 4 nop
    ror dh, cl
    times 4 nop
    call save0
    call setup
    jmp L253
    times 4 nop
L253:
    xadd dh, ch
    ror dh, cl
    call save1
    dec byte [PASS]
    jz Q253
    call setup
    jmp L253
Q253:
; case 254
    mov word [CUR], T + 16256
    mov byte [PASS], 4
    call setup
    times 4 nop
    xadd di, dx
    times 4 nop
    mov [bp+di], edi
    times 4 nop
    call save0
    call setup
    jmp L254
    times 13 nop
L254:
    xadd di, dx
    mov [bp+di], edi
    call save1
    dec byte [PASS]
    jz Q254
    call setup
    jc L254
Q254:
; case 255
    mov word [CUR], T + 16320
    mov byte [PASS], 4
    call setup
    times 4 nop
    xadd ebp, esi
    times 4 nop
    lodsd
    times 4 nop
    call save0
    call setup
    jmp L255
    times 7 nop
L255:
    xadd ebp, esi
    lodsd
    call save1
    dec byte [PASS]
    jz Q255
    call setup
    jmp L255
Q255:
; case 256
    mov word [CUR], T + 16384
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmpxchg bl, bl
    times 4 nop
    add [bx+0x9b59], bl
    times 4 nop
    call save0
    call setup
    jmp L256
    times 2 nop
L256:
    cmpxchg bl, bl
    add [bx+0x9b59], bl
    call save1
    dec byte [PASS]
    jz Q256
    call setup
    jbe L256
Q256:
; case 257
    mov word [CUR], T + 16448
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmpxchg ah, ch
    times 4 nop
    mov [di], si
    times 4 nop
    call save0
    call setup
    jmp L257
    times 0 nop
L257:
    cmpxchg ah, ch
    mov [di], si
    call save1
    dec byte [PASS]
    jz Q257
    call setup
    jnc L257
Q257:
; case 258
    mov word [CUR], T + 16512
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmpxchg di, ax
    times 4 nop
    imul ax, ax
    times 4 nop
    call save0
    call setup
    jmp L258
    times 11 nop
L258:
    cmpxchg di, ax
    imul ax, ax
    call save1
    dec byte [PASS]
    jz Q258
    call setup
    jmp L258
Q258:
; case 259
    mov word [CUR], T + 16576
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmpxchg esi, ebx
    times 4 nop
    movzx esi, byte [0x42e7]
    times 4 nop
    call save0
    call setup
    jmp L259
    times 5 nop
L259:
    cmpxchg esi, ebx
    movzx esi, byte [0x42e7]
    call save1
    dec byte [PASS]
    jz Q259
    call setup
    jc L259
Q259:
; case 260
    mov word [CUR], T + 16640
    mov byte [PASS], 4
    call setup
    times 4 nop
    lodsb
    times 4 nop
    sbb al, al
    times 4 nop
    call save0
    call setup
    jmp L260
    times 7 nop
L260:
    lodsb
    sbb al, al
    call save1
    dec byte [PASS]
    jz Q260
    call setup
    jmp L260
Q260:
; case 261
    mov word [CUR], T + 16704
    mov byte [PASS], 4
    call setup
    times 4 nop
    lodsd
    times 4 nop
    stosd
    times 4 nop
    call save0
    call setup
    jmp L261
    times 14 nop
L261:
    lodsd
    stosd
    call save1
    dec byte [PASS]
    jz Q261
    call setup
    jbe L261
Q261:
; case 262
    mov word [CUR], T + 16768
    mov byte [PASS], 4
    call setup
    times 4 nop
    stosb
    times 4 nop
    movzx edi, word [0xc970]
    times 4 nop
    call save0
    call setup
    jmp L262
    times 8 nop
L262:
    stosb
    movzx edi, word [0xc970]
    call save1
    dec byte [PASS]
    jz Q262
    call setup
    jnc L262
Q262:
; case 263
    mov word [CUR], T + 16832
    mov byte [PASS], 4
    call setup
    times 4 nop
    stosd
    times 4 nop
    lea bx, [di+47]
    times 4 nop
    call save0
    call setup
    jmp L263
    times 0 nop
L263:
    stosd
    lea bx, [di+47]
    call save1
    dec byte [PASS]
    jz Q263
    call setup
    jc L263
Q263:
; case 264
    mov word [CUR], T + 16896
    mov byte [PASS], 4
    call setup
    times 4 nop
    movsb
    times 4 nop
    sbb edi, edi
    times 4 nop
    call save0
    call setup
    jmp L264
    times 11 nop
L264:
    movsb
    sbb edi, edi
    call save1
    dec byte [PASS]
    jz Q264
    call setup
    jnc L264
Q264:
; case 265
    mov word [CUR], T + 16960
    mov byte [PASS], 4
    call setup
    times 4 nop
    movsd
    times 4 nop
    dec edx
    times 4 nop
    call save0
    call setup
    jmp L265
    times 4 nop
L265:
    movsd
    dec edx
    call save1
    dec byte [PASS]
    jz Q265
    call setup
    jnc L265
Q265:
; case 266
    mov word [CUR], T + 17024
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov bl, [0x8f93]
    times 4 nop
    xlatb
    times 4 nop
    call save0
    call setup
    jmp L266
    times 8 nop
L266:
    mov bl, [0x8f93]
    xlatb
    call save1
    dec byte [PASS]
    jz Q266
    call setup
    jmp L266
Q266:
; case 267
    mov word [CUR], T + 17088
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov dh, [0x2032]
    times 4 nop
    mov dh, 0x7
    times 4 nop
    call save0
    call setup
    jmp L267
    times 9 nop
L267:
    mov dh, [0x2032]
    mov dh, 0x7
    call save1
    dec byte [PASS]
    jz Q267
    call setup
    jnc L267
Q267:
; case 268
    mov word [CUR], T + 17152
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov ax, [0x554c]
    times 4 nop
    cmpxchg ax, dx
    times 4 nop
    call save0
    call setup
    jmp L268
    times 0 nop
L268:
    mov ax, [0x554c]
    cmpxchg ax, dx
    call save1
    dec byte [PASS]
    jz Q268
    call setup
    jc L268
Q268:
; case 269
    mov word [CUR], T + 17216
    mov byte [PASS], 4
    call setup
    times 4 nop
    mov eax, [0x6428]
    times 4 nop
    or cx, ax
    times 4 nop
    call save0
    call setup
    jmp L269
    times 4 nop
L269:
    mov eax, [0x6428]
    or cx, ax
    call save1
    dec byte [PASS]
    jz Q269
    call setup
    jc L269
Q269:
; case 270
    mov word [CUR], T + 17280
    mov byte [PASS], 4
    call setup
    times 4 nop
    and bh, cl
    times 4 nop
    mov bl, [bx+di]
    times 4 nop
    call save0
    call setup
    jmp L270
    times 4 nop
L270:
    and bh, cl
    mov bl, [bx+di]
    call save1
    dec byte [PASS]
    jz Q270
    call setup
    jnc L270
Q270:
; case 271
    mov word [CUR], T + 17344
    mov byte [PASS], 4
    call setup
    times 4 nop
    xor ah, bh
    times 4 nop
    sbb ax, ax
    times 4 nop
    call save0
    call setup
    jmp L271
    times 6 nop
L271:
    xor ah, bh
    sbb ax, ax
    call save1
    dec byte [PASS]
    jz Q271
    call setup
    jnc L271
Q271:
; case 272
    mov word [CUR], T + 17408
    mov byte [PASS], 4
    call setup
    times 4 nop
    cmp di, cx
    times 4 nop
    mov bx, [bp+di]
    times 4 nop
    call save0
    call setup
    jmp L272
    times 9 nop
L272:
    cmp di, cx
    mov bx, [bp+di]
    call save1
    dec byte [PASS]
    jz Q272
    call setup
    jnc L272
Q272:
; case 273
    mov word [CUR], T + 17472
    mov byte [PASS], 4
    call setup
    times 4 nop
    adc ebp, ecx
    times 4 nop
    xadd ah, ch
    times 4 nop
    call save0
    call setup
    jmp L273
    times 4 nop
L273:
    adc ebp, ecx
    xadd ah, ch
    call save1
    dec byte [PASS]
    jz Q273
    call setup
    jnc L273
Q273:

    mov eax, [SUM]
    out DATA_PORT, eax
    mov eax, 274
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
    dd 0x43470381, 0xae7f6f45, 0xbb589b62, 0x99478877, 0xbd169236, 0x1a3a7265, 0xfb5c8c5c, 0xda8, 0x97, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xbb194397, 0xf3f019f2, 0x3bdb115b, 0x827765c7, 0xb37d3d7c, 0xb1bb2669, 0xf5e390fb, 0x1238, 0x13, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xc039bbbb, 0xbb6427f1, 0x624d0795, 0xa385296, 0x3e6358a5, 0x7dfd28e2, 0xf7ca33f2, 0x6fc4, 0x7, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x4c1f6d37, 0xc9df50b9, 0xce8aaa9, 0x8f2cc2dc, 0x9051b2d6, 0x5272ddf9, 0x118ca05d, 0x62fc, 0xd2, 0xddf8, 0x29cbb078, 0xa2a9973c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x19d07033, 0xbcb3bae1, 0xbb7b3283, 0xee9f7e48, 0x381ca3aa, 0xc11b8e80, 0x48d0967, 0x5c88, 0x93, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x71bf0bbf, 0xbf3ba37a, 0x68b6dea7, 0x2d7b954b, 0x62eb32d5, 0x3a084995, 0xc74cbd06, 0x4d54, 0x17, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xf659553f, 0x56b062c3, 0xd344a2fe, 0xb083cb9, 0x7ffb6fd7, 0xe2c5532e, 0xca038944, 0x75a8, 0x16, 0x3fa0, 0x899e9da0, 0x27c8464, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x8755ce78, 0xde02bd31, 0x82f8712f, 0x30e74369, 0xb465c6e5, 0x1ee122d1, 0x224f6770, 0x3298, 0x12, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x74b3313b, 0x78de23c1, 0x7c4a2edf, 0x925a91c, 0x98d8cf7a, 0x80f182f5, 0xc14756c, 0x3058, 0xd7, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x75cae06, 0xbdcf95d4, 0xa09825dd, 0x940483f9, 0x507774ce, 0x233c9708, 0xcba078bd, 0x3494, 0x86, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x5ff90b50, 0x64bc5ece, 0x9becb7e3, 0xa7400648, 0xedc7be4, 0x176cb9de, 0x19563357, 0x6b78, 0x43, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x38df5f57, 0xa97fa3cf, 0x2d622778, 0x72a5caf4, 0x3ca66d4, 0x4ccf3a2c, 0xbc785867, 0x23a4, 0x56, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xefd54f7e, 0xbfb27665, 0xd2d84faa, 0x3406fae, 0x2ab491a2, 0x82f8d31e, 0xaee8119e, 0x3130, 0xd2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xf9592cb, 0x15a164c2, 0x21073d41, 0x45e74006, 0x523f3115, 0xfda3a35d, 0x378fdeb5, 0x7a24, 0xc6, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xbf7038f6, 0xfaeca939, 0xe4641f34, 0x736e2299, 0xc8576317, 0xb4f6d3cd, 0xe3e6dc38, 0x504c, 0xc2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x2e2d14c, 0x64178738, 0x87f612d6, 0x8a6f5063, 0x4ea180de, 0x2f7a547d, 0x5a3cda6e, 0x1794, 0x42, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x6f430ea6, 0x80748c2c, 0xc3ed879d, 0xf2c7607c, 0x4603d7c1, 0x11f70a82, 0x14b43a6, 0x5118, 0x57, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa40b71bc, 0x53a942e9, 0x8c58a3a4, 0xd3617c53, 0x837607d8, 0x4f59137, 0x1b5d3006, 0x68d8, 0xd2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xedf6723b, 0x4d646c8e, 0x509a30c3, 0xe65f23ef, 0xd018c4c1, 0x443933b4, 0xa346308, 0x74e4, 0x56, 0x33b4, 0x4c3fd374, 0xc51dba38, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x555c69a9, 0x2f0b6e78, 0xacc25a7e, 0xeef73604, 0xe0aecacb, 0x671e339f, 0xc538778f, 0x2ac8, 0x56, 0x81bc, 0x250f8efc, 0x9ded75c0, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xde9dbd38, 0xf347515, 0x5c394203, 0x9d6a4d16, 0x2fc2237c, 0xbe56de72, 0x309a6a58, 0x4bc0, 0xd2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x8b5707fb, 0x1f4c47ac, 0xcdce8b39, 0x3951926c, 0x93062327, 0xadcc062d, 0x8db49f73, 0x6af0, 0x93, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb98357cb, 0x2ce0603f, 0x32c0c7bb, 0x9ad5b64b, 0xf4c48c4a, 0xbf8e7412, 0x2f405cea, 0x1b40, 0x7, 0xb274, 0x43c03634, 0xbc9e1cf8, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa8814282, 0xdd797815, 0xdb1d4867, 0x444ac1f3, 0x4a6fb6ee, 0x6cdca548, 0x234510f5, 0x4f08, 0x42, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x6f80b273, 0x201119f, 0xcc040b75, 0xcd4ad411, 0x1b1a8257, 0x5e464893, 0xa28488cc, 0x4d60, 0x2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xbb851285, 0x9c377f4e, 0xe4b84d5a, 0xd119c99f, 0xc8dd7f96, 0x2e12baac, 0xfa0f9aaa, 0x6c14, 0xd2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x34adbce6, 0x87fd77b, 0x6dd78441, 0x394ad512, 0xc3087705, 0xc30770e3, 0xd4bec0a3, 0x71cc, 0x13, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xfd292f36, 0x66a267fc, 0xd1dea030, 0x319c6d09, 0x7a71cea9, 0x31773882, 0x490ab3d7, 0x5f4c, 0x17, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x13194c6b, 0x593a8dd8, 0xf9e7068b, 0x7723aaae, 0xc42a89c8, 0x70d1bbf4, 0x52eb46a5, 0x16bc, 0x53, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x7e197fa0, 0xac481935, 0xa37f2493, 0xd43f9ffd, 0x881c438a, 0x48d6465b, 0x9fcaa297, 0x31b4, 0x97, 0x586c, 0xd13c2eac, 0x4a1a1570, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb0e2c76d, 0xaa81aca7, 0xd103bd79, 0xfe51949d, 0xae6f3d27, 0x3ee07adb, 0x54586d9c, 0x71dc, 0x7, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x6ac6b5d, 0x733ebeb0, 0x7fec535f, 0x3616b478, 0xd9d321e9, 0x7187968a, 0x40565f3d, 0xb8c, 0x57, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x87c9403f, 0x610793c9, 0x1a2d8057, 0x6d24bd78, 0xaf929659, 0x289f25c0, 0xe9938591, 0x63ec, 0x97, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xbdef520c, 0x71251396, 0x1a71305f, 0x19145d19, 0x8eb0c724, 0x87c38f1e, 0x4b7606b6, 0x7e24, 0x97, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xe51a28b9, 0xe64e262c, 0x94cea68f, 0xba05787, 0x17ab5020, 0x6d845af6, 0x71464e10, 0x6d74, 0x83, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xfb289f0f, 0xf2ed0cd, 0x37661e81, 0x67cdccf6, 0x3d362984, 0x5b9f52ed, 0x379303d1, 0x219c, 0x53, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x1c922278, 0x5f2033dc, 0x74958e53, 0x438ab46d, 0x8301c37b, 0x790a4fd0, 0x12d5c09e, 0x3488, 0xd3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x266549fc, 0x8ce84604, 0x36ebbf59, 0xbc278b2c, 0x2ff8c872, 0xc1a26bfa, 0x189a740, 0x489c, 0xc6, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x971f1adf, 0xa4679a30, 0x63702473, 0xe577915f, 0xf5599dc9, 0x8f2e41dd, 0x900d575, 0x4edc, 0x52, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x14b00610, 0x949ea254, 0x5797b0d6, 0x215ebeda, 0x9ead9c3f, 0x182fddc6, 0xa08dcbac, 0x4110, 0x43, 0x62a4, 0x981fb764, 0x10fd9e28, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x42c9a0c1, 0xde62788f, 0x91b60d22, 0xbf9c4289, 0x993c8590, 0x8e3c59e3, 0x68a899d3, 0x19a4, 0x53, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x214eb7e6, 0x9d5a7c41, 0xd0f43dc0, 0x993dd2eb, 0xca9782dc, 0xa1edc910, 0x6a316eb7, 0x31b8, 0x47, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x120c778e, 0xb0bd6bd8, 0xa22b7c4f, 0x5ca42b98, 0xb6d906f8, 0x305ab6f2, 0x4269761e, 0x2a6c, 0xc2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xdf76599c, 0xcc367af5, 0xc5618277, 0xf005b632, 0x9276ac00, 0x8ad97400, 0xf4f47e79, 0x7e9c, 0xd2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa45c2ee9, 0xfdbaa445, 0x948c0347, 0x1f823363, 0x1f33ce4, 0x9044c93b, 0xa561491e, 0x6a30, 0x52, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xe702016c, 0xc7ad2635, 0x31b87b86, 0x93df6845, 0xcc2a6c53, 0x17ad3997, 0x4ee7ddd1, 0x1468, 0x96, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xacb831e7, 0xa68bc526, 0x93e8b4ca, 0xaf99a6f2, 0x393d47ed, 0xc19238da, 0xdb0e03fe, 0x70dc, 0x47, 0x7168, 0xc34090e8, 0x3c1e77ac, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x2149b9d0, 0x382da4a8, 0x4732a302, 0xf8b3d781, 0x8070766, 0xe362c506, 0x7cb3162e, 0x36b0, 0x92, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x5d368869, 0x82c3ac14, 0x809cdbad, 0x63c4608f, 0xb4b0ed9, 0xb199c5c1, 0xd431283f, 0x628c, 0xd6, 0x830, 0x66345930, 0xdf123ff4, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x339a01f3, 0x72c3d8c, 0xdfec12f9, 0x91b042a5, 0x71113bfb, 0xe9d20a32, 0x4f91c09, 0x4388, 0x47, 0x40e0, 0x4ef6bae0, 0xc7d4a1a4, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb2d509f0, 0x8f2d773a, 0x56963d61, 0xf2982413, 0x70e339c8, 0xd47948a, 0xba83fda, 0x7b44, 0x82, 0x74a4, 0x7eae2964, 0xf78c1028, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xd49285ed, 0xa40f3585, 0x298e76de, 0xe04d79f8, 0x4904da70, 0x53ea3260, 0x20a52971, 0x624c, 0x17, 0x3e0, 0x16f78de0, 0x8fd574a4, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb392b609, 0x4781c679, 0xbfbe0f5e, 0x998f2eb4, 0x1ddb2a05, 0x23c92f71, 0x1cef29cd, 0x218c, 0x16, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xf61411a0, 0x354030fc, 0x12c4842b, 0xe3c1c853, 0xb874248b, 0xa1a2d91a, 0x5347881d, 0x228, 0x7, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x1b667abc, 0xbb191ae6, 0x3946257b, 0x77e80df9, 0x98240fc4, 0xcd6e17b0, 0xcbbb2847, 0x124, 0x6, 0x4a48, 0x88c763c8, 0x1a54a8c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x7ea3b7a9, 0x3876c031, 0x55f8ec5, 0xc2e533c4, 0x45055981, 0x45017901, 0xb1edadfb, 0xa00, 0xc3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x6f27a4ce, 0x79f52666, 0xd7a8307f, 0xd1c1df4, 0x791d73d9, 0x41d48262, 0xc3525178, 0xf8c, 0x7, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xe809397b, 0x910263cf, 0x1ef4dede, 0xf4a7d625, 0x70b91dc9, 0x9b8a85bf, 0xa9dece0a, 0x1d44, 0x16, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa0252d67, 0xa46fa845, 0x5347b8ee, 0x7c3a9c83, 0x9bf0bd6a, 0x21546773, 0x986833a1, 0x4d5c, 0x17, 0x8cc0, 0x2810c0, 0x7905f784, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x3a6ab6bb, 0xfdec4d4d, 0x68077a92, 0x7722d65a, 0x1cc2d5e7, 0x82583ee3, 0xfb1f7d89, 0x3c0c, 0xc7, 0x35a8, 0x50998128, 0xc97767ec, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xeb78714b, 0x2c149a7a, 0x4fc21f22, 0x6e3f217c, 0x53562d1c, 0x252d8d99, 0xd88c22ad, 0x78dc, 0x12, 0x924, 0x331455e4, 0xabf23ca8, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa1d9d2af, 0x46902285, 0x1baab17c, 0x7f3c043e, 0x1262129, 0x85a9696f, 0x1cddc67f, 0x5724, 0x13, 0x8bf4, 0xebf317b4, 0x64d0fe78, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x4c4c37bc, 0x7baa0c24, 0xdf0947c9, 0x8f66859c, 0xbb4bc062, 0x1f69c63b, 0x6ed0ba71, 0x68b4, 0xd2, 0x23a8, 0x6a0b0f28, 0xe2e8f5ec, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x480a57a2, 0xf04234e8, 0xc75a682, 0x3bd27c7, 0xde118a6b, 0xe61fbc46, 0x837d6b8f, 0x530c, 0xd6, 0x2c30, 0x33513d30, 0xac2f23f4, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x4125c2f7, 0x2ae86daf, 0x27926c1b, 0x3a0516a, 0x43a93c4e, 0x7deb6b65, 0x1bce1992, 0x3360, 0x83, 0xa680, 0x14a59e80, 0x8d838544, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x8863356f, 0x59d8175, 0x15904af4, 0x6c6f3ce6, 0xe9dea2b0, 0x5591d91c, 0xe5f63ca8, 0xbfc, 0xd3, 0xd764, 0x64df3024, 0xddbd16e8, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x2400ae6, 0xd9003bf2, 0x94d24c99, 0xc264d3c, 0x9c5b400b, 0xfe5d5085, 0x2e58c3d3, 0x57dc, 0x43, 0x8b6c, 0xde7a71ac, 0x57585870, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xefe34024, 0xd742d36b, 0xc9960670, 0x7a7ea984, 0x212f4a78, 0xdcf1366, 0xc9bcbdb, 0xe20, 0x92, 0x24c4, 0xef960f84, 0x6873f648, 0xa224, 0x5acf1ee4, 0xd3ad05a8, 0x0
    dd 0x6479ddd8, 0x414f68af, 0xd5563c6f, 0x245bc561, 0xa11986de, 0xa323bbd1, 0xd881595d, 0x73d0, 0x7, 0x86dc, 0x15f3a1c, 0x7a3d20e0, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x1b888a34, 0xc87e4abc, 0x780d8788, 0x26d83a24, 0xd647aed4, 0xa4ed7c2e, 0x3b97b159, 0x593c, 0xd2, 0x3d68, 0x7e889ce8, 0xf76683ac, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x3750ad04, 0x2d54b1cd, 0x55c2937b, 0xe8ed5469, 0x94017ebe, 0x8f57d090, 0xc976d4f0, 0x4c08, 0x3, 0x825c, 0x7bb9d9c, 0x80998460, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xc40c7470, 0xdd6d7325, 0x1764b8f7, 0x374c89ed, 0x7fbf9084, 0x2a487bfb, 0xb27871be, 0x79b0, 0xd3, 0x4b8, 0x95c63b38, 0xea421fc, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x8ead0ec9, 0x3b9ad606, 0xd5602a23, 0x137d4830, 0x9501d338, 0xf6781c92, 0x9cb6ab96, 0x1e9c, 0x42, 0x2d4c, 0xb8dc3d8c, 0x31ba2450, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xc38947f4, 0x92c772c5, 0x31193ac8, 0x2d114ff, 0xdcf108d3, 0x342f42b0, 0x90b507c5, 0x13d0, 0x13, 0x93dc, 0xd28d371c, 0x4b6b1de0, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x462274c2, 0xbfd23a07, 0x2e2fdd2c, 0x8d7e532d, 0x28be36be, 0x77743b82, 0x2fcb72b2, 0x7cd8, 0x93, 0x8c00, 0x568ccc00, 0xcf6ab2c4, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xbef33491, 0xd8b5bcc1, 0x351689ed, 0x3a04b645, 0xa4451166, 0xe94c7281, 0xa1f627bd, 0x110, 0xc2, 0x6ea0, 0xb8f61ca0, 0x31d40364, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x38a83386, 0x2b240954, 0x5c013c96, 0x6a52a71a, 0x1dbd56d8, 0x3995537d, 0x7b4e7986, 0x978, 0x87, 0x2af8, 0x5fb4ed78, 0xd892d43c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x3dbad282, 0x2f4f6b72, 0x9dc6546e, 0x5ec39dc8, 0x6aa17c41, 0x11f480ed, 0xe571178e, 0x940, 0xc7, 0x9878, 0x1a4222f8, 0x932009bc, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xe785cd92, 0xf6806ec9, 0xa4098ee7, 0x3ca0c4a2, 0xeb00111f, 0xf93c9794, 0x63776f23, 0x6c0, 0x12, 0xb914, 0x73466ad4, 0xec245198, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x99a6986d, 0x555940d, 0x7ffc667, 0xad98372f, 0x2cdd1f4d, 0x509193d6, 0x853e9831, 0x1ea0, 0x6, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xecb1281, 0xe24cc264, 0xa3d9b4b3, 0xc38c2009, 0x3830b4eb, 0xe94a8855, 0x11320101, 0x6954, 0xc3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xba821a84, 0xee426a4e, 0xd7ee275c, 0x3e304db4, 0x5331adc2, 0xebeb7e52, 0xf2c03741, 0x1468, 0x82, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x67577566, 0x3487470, 0xa77a5df1, 0x3832a8f0, 0x63f16ec9, 0xe0df7bf4, 0xce4d8a39, 0x2e60, 0xd6, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xd0229edc, 0x726f2c82, 0x3709a58f, 0x62c9215a, 0xb76791fb, 0xdf5b5b69, 0x15d3cee, 0x21b0, 0x52, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x9111099, 0x1911cf40, 0x9a919338, 0x15d22aa9, 0xc8149389, 0xb84889e1, 0x2b45b861, 0x2a9c, 0xd3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x70f371f6, 0x9a4ac8a2, 0x380f3813, 0x3234fe6, 0x8c5dcafb, 0x1997a4d0, 0x98e60fa4, 0x2afc, 0x83, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x98dcc959, 0xb143b448, 0x7095395d, 0x992b861a, 0x3592d333, 0x9fddbe1c, 0xdcc01b29, 0x24d8, 0x12, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb9245aec, 0x876d47eb, 0x77f18a38, 0x6c856a02, 0x15b6dcdf, 0x19e16111, 0x6019ba7f, 0x89c, 0xc6, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xcfec41e7, 0x51c8aee2, 0x33b5be0, 0x36062650, 0x8f3c25c4, 0x815a6ce5, 0x8ff669bb, 0xe60, 0x97, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x6f1b86d4, 0x185d1447, 0x4b24881e, 0x577aa272, 0x83bda2ea, 0xdc25aedd, 0x2e999114, 0x62c4, 0x92, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x718a614c, 0xd814ff9, 0x95b39d78, 0xaf7f7e55, 0x11aa0297, 0x35fcb24a, 0xc2132a9a, 0x2944, 0x2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x22417e72, 0xe6bcc9ca, 0xd5987cbe, 0x88326514, 0xc01ecc50, 0xe805666b, 0xf19a859, 0x5510, 0xd6, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xbede1023, 0x57b4b4dd, 0x4326a1d2, 0xcd1153fa, 0x7c8f83da, 0xaba13aba, 0x3c784367, 0x3d50, 0xd3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xac2fd53d, 0x63e01d86, 0xb7f67cb, 0xd8e9490c, 0x348075b9, 0x978c8351, 0x946b3cf2, 0x73c0, 0x17, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x60dbbb25, 0xfe1059bf, 0x9b7633a1, 0x3f3c1881, 0x5f6a4b8e, 0x413e218b, 0x19b7cc78, 0x4804, 0x6, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x609f16f9, 0x1d740ea7, 0xb7587b10, 0x7319dbe3, 0x1bec439f, 0x3cc65e18, 0x831ca05d, 0x484, 0x87, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x39b6a392, 0x2b5f5f08, 0x5273dcf6, 0x39437894, 0x9d990497, 0x2fe5b3fc, 0xeeeaccd3, 0x1ca0, 0x13, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xf32d9244, 0x9f768fb4, 0x99e12d7e, 0x75f78611, 0xf3396640, 0x6b9dad60, 0x50452422, 0x7c28, 0x46, 0x881c, 0xc6b7575c, 0x3f953e20, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xd09e2a92, 0x110187f3, 0x2118a1df, 0xe82b88c1, 0xd72f547d, 0x9fe74375, 0x273cab22, 0x27cc, 0x87, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb1ae9354, 0x74ee4e59, 0x31fc2879, 0x8e810ffd, 0x731d3f1, 0x4b6124b1, 0xa1544f36, 0x17f4, 0x56, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x9586395b, 0xd1cdc21, 0x6d9019, 0x10b25d06, 0x256e1a5b, 0x82226857, 0xb38d6a13, 0x674, 0x96, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa087c9e9, 0xd0be6872, 0xf7aba0a0, 0xf71eafb4, 0xf3a104f9, 0xde98c1ac, 0x1ac2b757, 0x4644, 0xc7, 0x4f8, 0x23a4a778, 0x9c828e3c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x5d8f82c6, 0xa4ee6ced, 0xdef266f2, 0xc2185902, 0xc89c2b4f, 0xf0253419, 0x1fd456d4, 0x45b4, 0x56, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x5195b591, 0xd9760d8c, 0xcdfb9315, 0x3b201aeb, 0x343a92b, 0xdc374a54, 0x4ffb4174, 0x6060, 0x82, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x14d6ad7a, 0x15670d58, 0x50e6cebc, 0xaa21e51, 0xa96892f1, 0x7cf41790, 0xae119e0d, 0x6e68, 0x97, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa99c1aea, 0x52d7b768, 0x6ac7555e, 0x1809cce5, 0xa1b87fbe, 0x44d19c63, 0xe790cb64, 0x5da4, 0x7, 0xd144, 0x5115d404, 0xc9f3bac8, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x151b6d75, 0x5cd9cdb0, 0x70facf72, 0x61604919, 0xd15449d5, 0x173c5336, 0xf081f70, 0x360, 0x13, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x25f6fe9, 0x5f7b3cb5, 0xb7eb5b52, 0x90db9350, 0xbcda7a3c, 0x8a587bce, 0x68f74bf, 0x2644, 0x3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x3f66a33d, 0x22b417d4, 0xf1c67034, 0x718e4369, 0x49bcd466, 0x4f02db86, 0xfc17742e, 0x14b8, 0x42, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x68926f36, 0x46dede35, 0x92d9057a, 0x9917875c, 0x5507d229, 0x249b5bf6, 0xfda5d037, 0x2e48, 0xc7, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x4f919f59, 0x7868169e, 0xcfdeabe2, 0x4e1525d5, 0x780dae9d, 0x8891a41d, 0x3ded78c6, 0x4ef4, 0x43, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xeffdde57, 0x46a132a2, 0xbc34c1ff, 0xf3b4ba8d, 0x3da05682, 0x2e9ba875, 0x9f8a107e, 0x5544, 0x83, 0x958c, 0xd02a91cc, 0x49087890, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x4a655790, 0x113d9085, 0x508f3dcc, 0xa8b980ae, 0xc479305e, 0xaa8b5725, 0xd5fa08ac, 0x692c, 0x7, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xc00da875, 0x8d9c145f, 0xfd2b4a05, 0xb3aa1dd8, 0xfca9c1dc, 0x61fe25e0, 0xaa5b2915, 0x7734, 0x87, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x95f840e5, 0xae4c939d, 0x390bd03d, 0xf2932a3, 0xe97d303e, 0xc69d9bf1, 0x5e756108, 0x39d8, 0x96, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x7fcd163e, 0x28ac3d9e, 0x10429fdb, 0x86eb2580, 0xc36cb2d6, 0x90974ead, 0xf2d51a20, 0xfb0, 0xc7, 0x4eac, 0x3459b0ec, 0xad3797b0, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x547ea06b, 0x8286cae7, 0xd934b86d, 0x97fc6391, 0x440d7a07, 0x188a7b4f, 0x1e2eccee, 0x53dc, 0x87, 0xa030, 0x56757130, 0xcf5357f4, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x9b9c2ee, 0x206e8cd5, 0xc6ac6eb9, 0x68d9960c, 0xf5c285ab, 0x5cbeae40, 0x2bbf0272, 0x6108, 0x42, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x78aa26a1, 0xd8d74f68, 0xdaf5506, 0xc95b5093, 0x43acba3c, 0x82e65972, 0x7902874b, 0x60a0, 0x43, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x6b115b0c, 0xa59f811e, 0x5aff0f8d, 0x603a5406, 0x34279fa4, 0xbb4754af, 0x87323788, 0x25e0, 0x92, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xbda85af4, 0x60a24800, 0x83932b26, 0x111b628f, 0xd5e0aa09, 0xdd38d7e2, 0xa1be637c, 0x5e74, 0x86, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x8e98604d, 0x95073c74, 0xdc2b9b25, 0x55632180, 0xc27ed945, 0xcac7cf62, 0x3c6db27d, 0x7738, 0x43, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x4eb37f43, 0xec31bf9c, 0xd591acb2, 0x7c295288, 0x40d139b0, 0x19e677f5, 0x8600cfd7, 0x23ac, 0xd7, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x84eb78d0, 0x4d12816e, 0x9c7d8670, 0xc8100e7b, 0x54b133fa, 0xfad9be79, 0x8abead93, 0x5d64, 0xc6, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x6f3798da, 0x77d78786, 0xe8434141, 0xfadf5fd9, 0x79602806, 0x67514dd1, 0x20f22d04, 0x207c, 0x97, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xe4fe73ab, 0x80a4324d, 0x163685ed, 0x10df23ef, 0xb3e46d64, 0xa142039a, 0xa5e00ca2, 0x1a64, 0x12, 0xd00, 0xd12dfd00, 0x4a0be3c4, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x2a7eac35, 0xf346621f, 0xb1f6a890, 0xac576a50, 0xabda8da, 0x18fb0a1d, 0xac2e8c33, 0xe24, 0x97, 0x9650, 0xf2a3bd50, 0x6b81a414, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xf16c5af4, 0x62163194, 0xf2e3000, 0x3ab5d3eb, 0x606a5e49, 0x4576032b, 0x7fe076ed, 0x1058, 0x2, 0x2994, 0x5a8fb354, 0xd36d9a18, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xaa2b6803, 0x645bb015, 0xb15d4502, 0xde551ebb, 0xfde09f2, 0x32790c63, 0x4a9504cf, 0x2e6c, 0x93, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x8b529dcc, 0xd0f005d9, 0x3967b272, 0xcff417d1, 0x7bce8917, 0x84dc5256, 0x9bcbd2b1, 0x1db4, 0x87, 0x5254, 0xaf2ea014, 0x280c86d8, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xcf5d044c, 0x228a1823, 0x5c8013ed, 0x7cc7a906, 0x3531f0c, 0xa0f4bc9d, 0x63189ea0, 0x4fe8, 0x82, 0xbc9c, 0x272c23dc, 0xa00a0aa0, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x651e6ec9, 0x46742df7, 0x158b924f, 0x3c7a38e3, 0xe8a07a2b, 0x1409563d, 0x8a93c7ec, 0x7754, 0x87, 0x563c, 0xb7e1fb7c, 0x30bfe240, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x82d93ce2, 0x8847d853, 0x5b3d4c3a, 0x3250987e, 0x4ffe9c04, 0x68df0296, 0xd305655, 0x78f4, 0x2, 0x294, 0xe705bc54, 0x5fe3a318, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x981e273c, 0xc54dd310, 0x35385334, 0xe17f91c6, 0x4499dcf9, 0xb96c04bf, 0x13194708, 0x5bd0, 0x87, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xceefc049, 0x13bc3b4a, 0xacf530d4, 0xdae7540f, 0x59acb301, 0x7d9ab317, 0x3ad88128, 0x10b0, 0x42, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xe0d69f68, 0xd6490702, 0x8ba665c0, 0xb36b8941, 0xe9d9d12a, 0x14be708b, 0xb10f7657, 0x1a6c, 0x96, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x7a0c1e5, 0xc8e117ba, 0xb05ec26b, 0xd92787bf, 0xea0dc86f, 0x12fd642c, 0x53417d3c, 0x6938, 0xd7, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xc3013616, 0x25a481, 0xdca4ae02, 0xf7827fcd, 0x33c22441, 0xb6031c79, 0xb5128a48, 0x2cec, 0x3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x22452bdb, 0xd02f9752, 0xab470a1b, 0x634c7f2, 0x4f5f305f, 0xd4b9d1b0, 0x6a663b50, 0x5aa0, 0x46, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x30929d4d, 0xb8a82ab8, 0xcd1db2a2, 0x38bb28b6, 0xafa7c27e, 0xbf8661d8, 0xfdf74338, 0x1f48, 0x86, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xf6b81313, 0x38105ce0, 0x6ba32aab, 0xaabc4861, 0xc3fb2ec0, 0x355e3be4, 0xbeca63af, 0x36d8, 0xc3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x9e54d391, 0x63e54a5, 0x62af9df8, 0x1cb97026, 0x70de7057, 0x10ce4e7b, 0x54b374c7, 0x2588, 0x87, 0xc4fc, 0x37c74e3c, 0xb0a53500, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xacb59486, 0xc1129230, 0x5411d722, 0x835baa7b, 0x8608ded5, 0xd4a98ae5, 0xef8205e2, 0x1778, 0x97, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x81f85d0c, 0xea642eab, 0xf1550d04, 0xd0691fd9, 0xe60aa5dc, 0x19e01643, 0xdf2b368b, 0x6c9c, 0x52, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xafd49f18, 0x974f7dd4, 0xe0a0792e, 0xd4d0825d, 0xbcbc0466, 0xd3edb94e, 0xcf9336ec, 0x7e88, 0x12, 0x9de0, 0x762c07e0, 0xef09eea4, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xbbdd5932, 0xdfa25e5a, 0xdf1b030a, 0xc6faa450, 0xfa205a0f, 0x11d45e7a, 0x515a090c, 0x36d0, 0x12, 0x5e78, 0x88b008f8, 0x18defbc, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x8620b206, 0xe0b5532c, 0xdf1752de, 0x5967d96c, 0x4dce554e, 0xe5533c7e, 0x4a65c090, 0x1604, 0x7, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x1ffb8c51, 0xcc90d562, 0x449e4bcb, 0xf51d4b42, 0xbb7d49a0, 0x1f81d561, 0x6bc622e2, 0x3758, 0x42, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x29547a6f, 0x5bdb9a99, 0x44b79fd1, 0x8bf1a91d, 0x2bb352cf, 0xe138b3d2, 0x659029ad, 0x59c4, 0x52, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xd2186c4c, 0xb511c78b, 0x8bda3d21, 0xbc1b1011, 0x942615d, 0xdb568a65, 0x78dbdaa2, 0x7db8, 0x2, 0x2888, 0xb87c4e08, 0x315a34cc, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa022b639, 0xae187230, 0x8b338121, 0xf57896e0, 0x1d2d5c27, 0x302b76e7, 0xb1fca460, 0x261c, 0xc3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xe3d79c89, 0xe3d13a67, 0x6fffd607, 0x64038289, 0x328946f, 0xca474537, 0xa59c0a1f, 0x5d4, 0xc7, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xc06c52e4, 0x7f05a3da, 0x1b0cbb5f, 0xae57a500, 0x33403b6c, 0xe2b1b175, 0x2fccd009, 0x33c, 0x42, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x59c5b392, 0xa8e2beca, 0x82d45820, 0x8652b442, 0xf940952d, 0x42986fa8, 0xa2829154, 0x45d8, 0x87, 0x510, 0xf8d81010, 0x71b5f6d4, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xc19b0d11, 0x7cceb0cd, 0x4c5952a7, 0xab3ead89, 0xffaedac0, 0x305ea4a5, 0xcbb35f88, 0x378c, 0xc3, 0x596c, 0x8b5dfac, 0x8193c670, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x62999bea, 0x2195b5d8, 0xc6bfb046, 0xe4493123, 0xbc7c68a7, 0xbc4c42, 0x9c6aa2cf, 0x30bc, 0x3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x6511026d, 0xd45c9253, 0x32f007a8, 0x4e2d9c1, 0xdb0b22b, 0xcbb98b3c, 0x24f38ef7, 0x56f8, 0xd2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x367ac517, 0x802368d1, 0x124c3c7c, 0x2104b44e, 0x14f74fad, 0xa12d2d5a, 0x1ac69b27, 0x6990, 0xc7, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x84a1d0d5, 0x2041b566, 0x21b27510, 0x150c61d9, 0x80926b15, 0x236b8587, 0xc47e56f0, 0x4b5c, 0x12, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xad28b724, 0xffdb1d69, 0x3df5ceaf, 0x6646a6c1, 0xdb4db33d, 0x28fe5b7c, 0x48645928, 0x5e10, 0x3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x6e6a9f45, 0xa5dc771, 0xf525401d, 0x4670818b, 0x58c8ca1c, 0x59c07419, 0x4a2fb1c0, 0x188, 0xd7, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xc815ce61, 0xa30e46e5, 0x48471456, 0xb0022cc6, 0x5c6da9c3, 0xe8755d9d, 0x2e8d0e2e, 0x4090, 0x52, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x849f507d, 0x81f70dbc, 0x6f06ace7, 0x3b3e16d6, 0x51ad9035, 0xb3aba86f, 0x166419c3, 0x5a24, 0x92, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xccbfb309, 0x41e5916c, 0xe99aab55, 0x565aaddd, 0xbe0ad10a, 0x9787cd6f, 0xd8e77e0a, 0x32f0, 0x13, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xcee11d8c, 0xdb1da496, 0x230161ca, 0x5e4775f5, 0x5f887b29, 0x1bbeb2ae, 0x32f81b13, 0x7bf8, 0x12, 0x25a0, 0xe742a3a0, 0x60208a64, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x2d38b276, 0xd6215266, 0x9ba12bec, 0xda35761f, 0x8c696e73, 0xcb8a9338, 0x5b6714ed, 0x4f70, 0x43, 0x9338, 0x770341b8, 0xefe1287c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x3880cc, 0x14b846c7, 0x5bdd9fdc, 0x2cf3440, 0xa312592f, 0xf65087bf, 0x36f7c230, 0xd24, 0x46, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x343d7384, 0x82d34729, 0x98b1bcf6, 0xb711d5ea, 0x8082701, 0x44f910ea, 0xd93f6138, 0x1ec4, 0x56, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x9b4ab1d3, 0x67ccc437, 0x33fc552a, 0xbe21685d, 0xa1d2597e, 0x76897cf3, 0xeb134336, 0x7560, 0x2, 0x4b84, 0xd5419a44, 0x4e1f8108, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x55265904, 0x9a4b0d87, 0xc2918a99, 0xbd092bea, 0x90dfaf42, 0xdfe24c2f, 0xb4acb20a, 0x71b4, 0xc6, 0xbcb8, 0x753d7338, 0xee1b59fc, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x8e55cace, 0x1f4ceae, 0xec10172b, 0xebe30e06, 0xc50e09cb, 0x5947aef9, 0x4f7687b4, 0x5b20, 0xd2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa7e14a86, 0xd9fe472b, 0x73b04e4a, 0x4ae376ca, 0x869f84c0, 0xb290c093, 0x65b8c785, 0x5cb8, 0x82, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x28b5bd5a, 0x747256c1, 0xe68b9a0b, 0x8e08dc7e, 0xe09de50, 0xb5f4a839, 0x8beaaa2c, 0x73d8, 0x46, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x9ba50483, 0x1d8b1529, 0x149093ed, 0x9e9c074f, 0xca282fbe, 0x4eeda214, 0x59d324e9, 0x7ec8, 0xc7, 0x8588, 0xdfb19b08, 0x588f81cc, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x62a3bf3d, 0x3f1cc940, 0x3730b9eb, 0x2c761565, 0x90ee6fc1, 0x36645dab, 0x1d91586a, 0x5b64, 0x2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x72092ffb, 0xd3fc8062, 0xf62636fd, 0x39cfd2d1, 0x899e5138, 0x4a5b439a, 0x779e2ac9, 0x7940, 0x42, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x44b5897, 0x79771f34, 0x28d7153b, 0x5d196338, 0xb992da97, 0x4853bd17, 0x12229334, 0x5c98, 0x97, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xae547261, 0xf8315a25, 0xab54262c, 0xa59bb1d7, 0x7190800f, 0x603d8002, 0xb7317816, 0x18b0, 0xd3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x2e9c0237, 0xe3152282, 0xd016062b, 0x65f6d1b5, 0x6bd509c, 0x165c2d93, 0x7d0d2d, 0x758c, 0x93, 0x5014, 0xb25cd1d4, 0x2b3ab898, 0x4728, 0x1b6b1aa8, 0x9449016c, 0x0
    dd 0x9bbd6b4a, 0xf57cccdc, 0xcd097f67, 0xa92d0c98, 0x4206c932, 0x7fa2bfeb, 0x612b795, 0x7600, 0x86, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xbf394459, 0x1ea74ae8, 0xee515630, 0x2c488e7e, 0xd23e59f9, 0x1b5d30c1, 0x731596ef, 0x59c4, 0x7, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xee621ad8, 0xbdf9de12, 0x2ad3d567, 0x1bb068a8, 0x5395b670, 0x76103d46, 0x419e5c40, 0x6f58, 0x16, 0x1360, 0x72d5c560, 0xebb3ac24, 0x3d44, 0x3ebb8004, 0xb79966c8, 0x0
    dd 0xd17493e9, 0xa65b8332, 0xf97453a0, 0x7089c9f7, 0x262191fe, 0xfea76ed4, 0xa41d0c66, 0x48b4, 0x46, 0x7b38, 0x439aa9b8, 0xbc78907c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x9953247b, 0x15cf6ecd, 0xa339bd40, 0xefab1af8, 0xd0f3c25, 0x2092584f, 0x8da58682, 0x3c8c, 0x92, 0xb250, 0x3f31950, 0x7cd10014, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x52552c38, 0xed879a39, 0x5a537f60, 0xec428e3f, 0x7c524ba3, 0x44391e4a, 0x280ac73, 0x43c4, 0x7, 0x8488, 0xa837ea08, 0x2115d0cc, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb44170b0, 0x90fabde8, 0x770134d4, 0x681f1dae, 0xc86e6e53, 0x7d2b1548, 0xdc8a0239, 0x600c, 0x52, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x73cfacd1, 0x6ffd04a9, 0xd6428115, 0x1d7bd10f, 0xab48c024, 0x5a508a42, 0xc3030ad3, 0x6aa0, 0x96, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x30808ab3, 0xd92c854e, 0x2dff227e, 0x868f7043, 0xe2d6f18, 0xec322a1d, 0x2eab2d44, 0x6c58, 0xc2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x81ee8260, 0x702d63cc, 0x6eb1d4f1, 0xf90c0845, 0x99fda609, 0x8418acca, 0x58f988cf, 0x12a8, 0x92, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xc42823a5, 0x340c28f9, 0xe3967f0a, 0x634847ef, 0xaecd9e7, 0xda17c9a, 0x6e0f6fde, 0x7c00, 0x7, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xbcce0b07, 0x10621ab1, 0x7c485f1b, 0x164578ab, 0xbfc88e6a, 0xd5cd2176, 0x4b456ec8, 0x56d0, 0xc2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xc1d722f0, 0x8b11ae9b, 0xcdf19317, 0x9c6d0f7f, 0xfe6cb7de, 0xeca55dbb, 0x73698a38, 0x58e0, 0xd2, 0x3a00, 0x91921a00, 0xa7000c4, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa4e50efc, 0xca676d0b, 0x441b74cb, 0xf96430f9, 0x23978608, 0xcc828458, 0xfe7aea3, 0x452c, 0x47, 0x7bb0, 0x6d9bb4b0, 0xe6799b74, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xdd765c50, 0x2685adc8, 0x30db58bf, 0x30107d14, 0xbee0bfc8, 0x576001ee, 0x8dc4c86, 0x300, 0x92, 0xde98, 0xc77bf18, 0x8555a5dc, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x4d53c308, 0x35eed033, 0xdf88bb60, 0x19401e73, 0xbd6230, 0xe439d631, 0x4226a564, 0x5dc0, 0xd2, 0x22f8, 0xa3e76578, 0x1cc54c3c, 0x4808, 0x8bf59588, 0x4d37c4c, 0x0
    dd 0xc9de0a6b, 0x7c845e72, 0x375a528, 0xf6fd2bed, 0x42af9646, 0x2c5d7e7b, 0x2976a0b3, 0x7008, 0xd2, 0xa0f8, 0xf1cc8378, 0x6aaa6a3c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x4aaace0f, 0xa1edb375, 0xa7075e87, 0xedcd8b14, 0xe031cdd0, 0xb0f49b28, 0xcd6471e1, 0x3824, 0x13, 0xd244, 0x888f8504, 0x16d6bc8, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x2e5a31a0, 0x49ccb38, 0xf61982c5, 0x89c96e3b, 0x5c2f4121, 0x217e74d4, 0xa9c589fd, 0x3e04, 0x6, 0xc98, 0x8aa48d18, 0x38273dc, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x2ac5958, 0xd2c2ec8, 0x64bdb449, 0xfd02b76d, 0x3f3860a7, 0x422cb5af, 0xe4f6197b, 0x15c4, 0xc3, 0x1978, 0x94e353f8, 0xdc13abc, 0x4fb0, 0xe4b148b0, 0x5d8f2f74, 0x0
    dd 0x3bb469c1, 0x3217585a, 0x23467a67, 0x190fdccf, 0x7a9a8dc9, 0x5b924d6e, 0x5aee0f08, 0x1560, 0xd3, 0x56dc, 0x9a8e0a1c, 0x136bf0e0, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x712f5a53, 0xad0b90e9, 0xae6dc5d5, 0xbf0c0e17, 0xd6338ae1, 0x71b6811a, 0x9f01975b, 0x1464, 0xd2, 0x785c, 0xdcfab39c, 0x55d89a60, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x54e33451, 0x4ee221a5, 0x2b1fc3db, 0x20490303, 0xb0e07f8f, 0x80696d3c, 0xe1ca84f4, 0x60d4, 0x96, 0x492c, 0x33c636c, 0x7c1a4a30, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xc528253b, 0xdbee71b8, 0x8741a5f7, 0x4988271d, 0xb7253cdf, 0xb846600a, 0xe214939c, 0x4e58, 0x7, 0x5104, 0x65ee7c4, 0x7f3cce88, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xbd7763ac, 0xde68581c, 0xf468c609, 0x2396046c, 0xcd0d5608, 0x175e255b, 0xc58b62ef, 0x38ec, 0xc6, 0x4aa8, 0xdd950628, 0x5672ecec, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x53c8995, 0x2dfe7a95, 0xf24d102f, 0x1ef227ca, 0x8761b047, 0x7436c8b8, 0xf8fcd627, 0x52cc, 0x13, 0x2adc, 0x11a39e1c, 0x8a8184e0, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x187d547a, 0x6bed201c, 0x713f37fb, 0xff48c97, 0x16b3936e, 0xe9e61b19, 0x82af99a1, 0x33ec, 0x47, 0xd2a8, 0x563b0e28, 0xcf18f4ec, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb348720, 0x1fa44fd9, 0xdaac54e0, 0x6d5969fd, 0x6b90de85, 0xae224691, 0x9a54276d, 0x5364, 0xd6, 0x6dfc, 0x5d6c273c, 0xd64a0e00, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x62f02a11, 0xcd83b0f3, 0x40f8a369, 0x76d915e, 0x67493283, 0x8567d0f0, 0xc0085596, 0x5a64, 0x92, 0x19d8, 0xe9b0f658, 0x628edd1c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x6a60751e, 0xc602734d, 0x9a9f0215, 0x820d701, 0x61cbd251, 0x68ef8f22, 0xb774c3bc, 0x23c0, 0x57, 0x8f20, 0xc3e91520, 0x3cc6fbe4, 0x8ee8, 0x27c67668, 0xa0a45d2c, 0x0
    dd 0xece295f8, 0x2dfd409e, 0xad756075, 0x56cbdddf, 0x5748c5d1, 0x5882be90, 0x94a67319, 0x6048, 0xc3, 0x170c, 0x66889b4c, 0xdf668210, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x4d5e6dab, 0xfa585fa1, 0x4fc8790b, 0x1c0ccd7f, 0x55f64482, 0xd1c3a0b5, 0x22236928, 0x3ca0, 0x42, 0x790, 0x83884a90, 0xfc663154, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x5ab256ea, 0x69933486, 0x4c7ca075, 0x55c93f12, 0xb8b43ee2, 0xe843666c, 0x93e41051, 0x2e98, 0x6, 0x3ee0, 0xe00358e0, 0x58e13fa4, 0x4f30, 0xc8f47030, 0x41d256f4, 0x0
    dd 0x621f39ea, 0x44d54ad4, 0xe3fda97, 0xc2168446, 0xd056bd66, 0xbc11dc83, 0xf0624a66, 0x79c4, 0x42, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xd83c4938, 0xecfe6390, 0x68d00b2d, 0x588cb35, 0x7c079a8b, 0x4f01982b, 0x333633c8, 0x21f4, 0x17, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xdfc764c1, 0xbe4b6a44, 0x6abc38de, 0x897d418f, 0xec27c5a9, 0xa1cbc3a3, 0x74d082cc, 0x460, 0x12, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x74f91cea, 0x683b3a6, 0x7cb7b40e, 0x90feacea, 0x53bb0547, 0x4d962694, 0x4f04dee0, 0x1000, 0x13, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x61cf9134, 0x716b54aa, 0x50d45b30, 0x5021c595, 0x44f5ddf1, 0xf28bccd5, 0xdd1c5d, 0x1dc8, 0xc3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa5234151, 0x5146d9b8, 0x6f61743c, 0x7a09203c, 0x14f90220, 0x93e96c21, 0xbcc12db3, 0x2b0, 0xc2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x1aebb47b, 0xff214001, 0x1e8cabe3, 0x48aab211, 0x2d9f1100, 0x6e6fb410, 0x72e5a9f2, 0x1e7c, 0xc2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x4be8c5db, 0x3ab3c668, 0xc46b37dc, 0xde6da9ae, 0xafe9ce17, 0x67d268e0, 0xd9f5d529, 0x1008, 0x2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb01230e5, 0x3c97b0d1, 0xd5a0538d, 0xb3bf3fdc, 0xc1e6c4d2, 0xc6c10666, 0x67807eb9, 0x888, 0xc3, 0x664, 0x1a85af24, 0x936395e8, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x5e042ef3, 0xb38e1e5f, 0x8aec0a5, 0xf1eebe13, 0x16946619, 0xe518185a, 0x3f51c3fd, 0x4708, 0x92, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xe0b72282, 0x5d1ca374, 0x4de5b507, 0x868a876, 0xd02dd5ea, 0x26958402, 0xebe5b8e8, 0x4094, 0x6, 0xcd5c, 0x4862789c, 0xc1405f60, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x7cd3bf02, 0x3311b77d, 0x4d93db8e, 0xc6d267ab, 0x4d56d0b7, 0xac238f69, 0x1124e5, 0x5d04, 0x96, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xc4a96797, 0xbd9c10f9, 0x302a2cff, 0x3d6f52f0, 0x104605f5, 0xfc53a3f1, 0xe312932, 0xfdc, 0x16, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x5669de0a, 0x7c18b4f3, 0xa0113795, 0xa08b7145, 0xe35a8a42, 0x30d0858, 0xf990587, 0x10e0, 0xd3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x73d5185, 0xb940a77, 0x2cc1ab8e, 0x9c7634f1, 0xa4fabfe, 0xe75912d8, 0xaec640fd, 0x5b28, 0x83, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x99788f84, 0xf58d9836, 0x12b17efe, 0x2737b073, 0xeb10868e, 0x2f32b274, 0x37e4199a, 0x25a0, 0x43, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x2cac40a3, 0x239e9d9e, 0x8866b4e5, 0x492cc3d2, 0x4810ec8, 0x78ccbc7e, 0xf9a6b9af, 0x3994, 0x13, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xca5b1663, 0xa48b0fd2, 0x206cda49, 0x5e506b01, 0x4c0d5b47, 0x207aab3f, 0x23dcd6f, 0x6704, 0x13, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x67899b44, 0x5f170574, 0x13011daa, 0x217f533a, 0x9c2060b7, 0x63b30985, 0xd793d427, 0x2dd8, 0x93, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xd78323c1, 0xddc51eaf, 0x69123ddd, 0x704b1a7c, 0x74ee26d9, 0xcb219a84, 0xa923b938, 0x468, 0x56, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa123165d, 0x5a6d4a6c, 0xed965279, 0x23ef292e, 0xf4bbde9c, 0x4506644d, 0x6af75dfb, 0x47c8, 0x42, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x9072650d, 0xf719b4f0, 0xe7141938, 0x9e2c4330, 0x1a651297, 0x8aadc729, 0x88a9d86b, 0x4400, 0x47, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x5cda36dd, 0x2d5117c6, 0xa9531853, 0x463d16bb, 0xe13d6387, 0x7ddc80ee, 0x9b6ec799, 0x420c, 0x56, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x19495bbb, 0x916db50e, 0x23fdb6f0, 0xa1c36abb, 0x5cd050d, 0x7f35160f, 0x6c335abb, 0x4480, 0xc3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x9c41068a, 0x235e4361, 0x855b4c5c, 0x6872c8b9, 0xe0f9de01, 0xecfab87d, 0x15cb3d83, 0x2978, 0x82, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x9f1f6b73, 0x449ba948, 0x8c9f096c, 0xd40f59b9, 0xee521003, 0xc52b2d3, 0x950caaf2, 0x4d28, 0x83, 0x5370, 0x34b9a070, 0xad978734, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x9d855ba3, 0x15209334, 0x5ba6c624, 0x632db5ec, 0x481b3239, 0xf15fcc3d, 0x4fc82736, 0x2c28, 0x56, 0xc86c, 0x16799eac, 0x8f578570, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x1795b984, 0xe1e598e, 0x226db663, 0xcdf477f3, 0xada4c756, 0xfe8a5a3c, 0xc8d5abfc, 0x566c, 0x2, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xbe81cd1e, 0x3f95be08, 0xa6daad5, 0x5dd1a0c5, 0xd1fcdb9e, 0x4fb9d367, 0x24285e92, 0x791c, 0x12, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xe050486c, 0x63e820f7, 0xbab5228d, 0x20b33a6a, 0x4ca11fbb, 0x40422675, 0x106a36ed, 0x72cc, 0x56, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb7f7a08, 0xd8d719b5, 0x24cfa734, 0x50a01448, 0xf5772cd7, 0x77cd4899, 0x19dd4e52, 0x762c, 0x47, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x367c75a4, 0x57673d23, 0x5229b23d, 0x8ef108d8, 0x3bd1d7bc, 0xf29b27c1, 0xd366be79, 0x704, 0x7, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xcf714739, 0x71afa91a, 0x72647670, 0xa130c43, 0xc990c157, 0x6e7062f4, 0x61e8ba9f, 0x7268, 0x52, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x31b18107, 0xc0a526b3, 0x1cea645f, 0x2f05ab5b, 0x61d0c77, 0xb1a1c460, 0x51ac52da, 0x7e74, 0x46, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x7cb83650, 0x55a99102, 0x299179ba, 0x93b37384, 0xcc6c6322, 0xe16cd711, 0x60c4d68b, 0x2fdc, 0x47, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x5ae4d6ac, 0x27781465, 0x1de845d8, 0xd4e70cae, 0x437471a8, 0x154c3d6f, 0xc950779a, 0x5164, 0x3, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa2d87b9c, 0xa8b08ebd, 0xaab3d3d, 0xdfb1b7bc, 0x54a85513, 0x441248ad, 0x1fb3710, 0x79a4, 0x46, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xe205349, 0xd47a5fca, 0xd6fcd84b, 0xb6f13a3b, 0x8c25abfc, 0x815043ff, 0xaca94a9d, 0x34f8, 0x93, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x28f2c167, 0x6f8e6306, 0x6c8b142c, 0xd09a8602, 0xd1075109, 0x5402086e, 0x93c3ac61, 0x1224, 0x57, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xe292252e, 0x3a016c71, 0x16b42572, 0x729112ea, 0xe7f14800, 0xa27f1dcf, 0xc8b8d1b9, 0x29d0, 0x12, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xd408cdd6, 0x59d24d9f, 0x67235ee1, 0xaf6f122d, 0xacb4df1, 0x47ef0961, 0xf60553c5, 0x1cf0, 0x6, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xa13951e8, 0xc46e9695, 0xf48d1be3, 0x35ee0bd6, 0x11e72c24, 0x4e4c28cb, 0x9ab37637, 0x64b0, 0x93, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb1ffd4c9, 0xeb08736d, 0xc498ec1, 0x5f081a1a, 0xc5a78969, 0x76538654, 0x5419668c, 0x1848, 0x83, 0x6f8, 0x92980978, 0xb75f03c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x32f8bb3, 0x5265bb82, 0x59168c38, 0xbb4250d1, 0x390e92c6, 0xa3fa48d6, 0xaf417b77, 0x54cc, 0x53, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x86eb1a5b, 0xc59e9a14, 0x7e6c0f77, 0x803305c9, 0xd796c2ab, 0x7c449ab0, 0xd49f0697, 0x6ee8, 0x83, 0x356c, 0x3b98fbac, 0xb476e270, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x1471ce8a, 0xada0c6b6, 0x774d0ada, 0x61e28532, 0x2fd6943b, 0xe314a305, 0xd93bd12d, 0x1500, 0xc2, 0xa304, 0xcb5999c4, 0x44378088, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x3e75168c, 0xc4e02f01, 0x790a8d99, 0x7df2a1db, 0xd46f8eae, 0x9fc8518, 0xb76c8c7e, 0x6920, 0x12, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb51eca94, 0x136f5edd, 0x1bc64ebe, 0x38033b00, 0x1119b26a, 0xdbb3a797, 0xe47cb8d4, 0x968, 0x53, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x98a2d96c, 0x5a320ab0, 0xb3090b54, 0xbc6e74ea, 0xea90b311, 0x8c12184c, 0xae5a8dc2, 0x42f0, 0x86, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x70cf4843, 0x4b7b8bd, 0xef7b9bf5, 0x64b44ba6, 0xf163ad5a, 0xf777717c, 0xdd4dcde7, 0x393c, 0x87, 0x717c, 0x1f9612bc, 0x9873f980, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xb221bf24, 0x776dc6ef, 0x58fcc241, 0xe999b7ad, 0xd508cfdb, 0x58a4d596, 0xa472cff4, 0x2b8c, 0x6, 0xd594, 0xa0529f54, 0x19308618, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x8bb8b1ff, 0x6ebbadd0, 0x2d622903, 0x8947a57d, 0x7e4716a0, 0xa59537a2, 0x3e986cb, 0x1174, 0x87, 0x37a0, 0xcdd115a0, 0x46aefc64, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x63cddc9a, 0x2657c0cf, 0x49c574f5, 0x84e9dbe7, 0xcda33b5d, 0x4483d61a, 0x4d0e1fcb, 0x2a94, 0x16, 0xd618, 0x34ed5e98, 0xadcb455c, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x3fb67baa, 0x261c7429, 0x1982701, 0x5d47c00b, 0xd0cb1834, 0x21aad5f6, 0x5c22b4b4, 0x7e84, 0xc2, 0xd5f4, 0xf52041b4, 0x6dfe2878, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x5e8033e2, 0x7054d50b, 0xd2277e9c, 0x562428bb, 0x49e8b198, 0x76740970, 0xcb4593af, 0x6420, 0x93, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xe7961b29, 0xcfea2761, 0xd90d6360, 0x40162df6, 0x96af110a, 0xd1a45e96, 0xe9ca05d2, 0x6ed4, 0xd6, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x8fb7afde, 0x2287342b, 0x7431456d, 0xce138b2, 0x394c4a4f, 0x258e1efe, 0xe482af72, 0x7cc4, 0x57, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x18c27972, 0x74f53bb8, 0x5ebe1601, 0x97f277fc, 0xb1e9aaec, 0xb5e8b315, 0xb6a7d4a7, 0x6914, 0x87, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x4d62862e, 0x5b79dd8f, 0xe0954fde, 0x3f7767f7, 0xcc4d82a9, 0xf49dda0a, 0xc7e05eb4, 0x52f0, 0x56, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0xd162c294, 0x7d45065c, 0x43c4a9a0, 0x473c7bee, 0x8b82da3b, 0x5e912790, 0x83b33abd, 0x13ec, 0x52, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x5205cc45, 0x49009811, 0x41f921bb, 0xfc07c575, 0x9ecd4020, 0x424b0d93, 0xfb3d4b6b, 0x6b44, 0x86, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
    dd 0x6396ddf3, 0xd9b797a9, 0x9c31250d, 0x4eebb614, 0xe03e3463, 0xdaaca4f8, 0xb3ee8e25, 0xafc, 0x52, 0x40, 0x8dde6c40, 0x6bc5304, 0x40, 0x8dde6c40, 0x6bc5304, 0x0
