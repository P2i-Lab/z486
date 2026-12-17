; p2i_ucflg.asm - P2i Lab, 2026-12-17: SALC (D6) and INTO (CE) right behind every kind of instruction (real mode)
;
; The first words of these two test the microcode's own flags, which take a copy of EFLAGS at the issue: an addition that the
; instruction before makes for itself (an address, a pointer, a jump's target) must not be seen there. Each instruction runs
; followed at once by SALC, at once by INTO, and by both spaced out, with CF and OF clear and set; AL and the number of
; overflow traps must be the same. Three passes (kept targets of the Fast core). The jumps lie around 8000h, so that the sum
; of IP and displacement carries and overflows. Port E4: for the first cases that differ their number and values, then a
; checksum, the cases that differ (0), the number of cases. Port E0: 01 passed, FF failed.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

SEG_D     equ 0x2000
SEG_STACK equ 0x7000
V_SUM     equ 0x8000                ; SS-relative
V_BAD     equ 0x8004
V_N       equ 0x8008
V_TRAP    equ 0x800C                ; overflow traps
V_AL      equ 0x8010                ; spaced out: AL
V_TR      equ 0x8014                ; and the traps
V_PASS    equ 0x8018
V_FL      equ 0x801C                ; the flags to start with
V_SP      equ 0x8020
V_PTR     equ 0x0600                ; DS-relative: pointers for the jumps through memory

%macro CASE 1+                      ; an instruction (it may leave any flags and registers but SS, DS, SP)
    call setup
    %1
    nop
    jmp $+2
    nop
    nop
    nop
    salc
    call keepal
    call setup
    %1
    nop
    jmp $+2
    nop
    nop
    nop
    into
    call keeptr
    call setup
    %1
    salc
    call sameal
    call setup
    %1
    into
    call sametr
%endmacro

; a jump: %1 its form up to the target; the target holds SALC, INTO, or the spaced out ones
%macro JCASE 2+
    call setup
    %2 %%a
    nop
%%a:
    nop
    jmp $+2
    nop
    nop
    salc
    call keepal
    call setup
    %2 %%b
    nop
%%b:
    nop
    jmp $+2
    nop
    nop
    into
    call keeptr
    call setup
    %2 %%c
    nop
    nop
    align %1
%%c:
    salc
    call sameal
    call setup
    %2 %%d
    nop
    nop
    align %1
%%d:
    into
    call sametr
%endmacro

%macro RETS 1                       ; a routine that only returns
    call setup
    call %1
    nop
    jmp $+2
    nop
    nop
    salc
    call keepal
    call setup
    call %1
    nop
    jmp $+2
    nop
    nop
    into
    call keeptr
    call setup
    call %1
    salc
    call sameal
    call setup
    call %1
    into
    call sametr
%endmacro

    jmp near start

setup:                              ; registers, memory, flags as [V_FL]
    mov dword [0x0200], 0x7FFF8001
    mov dword [0x0204], 0x00000003
    mov dword [0x0208], 0x80000000
    mov dword [0x020C], 0x3F800000
    mov word [0x0210], 0x027F
    mov dword [0x0214], 0x00020300  ; a far pointer
    mov eax, 0x00007FFF
    mov ebx, 0x00000200
    mov ecx, 0x00000003
    mov edx, 0x00008000
    mov esi, 0x00000200
    mov edi, 0x00000400
    mov ebp, 0x00007F00
    mov dword [ss:0x7F00], 0x00007F40
    push word [ss:V_FL]
    popf
    ret
keepal:
    movzx eax, al
    mov [ss:V_AL], eax
    cld
    ret
keeptr:
    mov eax, [ss:V_TRAP]
    mov [ss:V_TR], eax
    mov dword [ss:V_TRAP], 0
    cld
    ret
sameal:
    cld
    movzx eax, al
    mov ebx, [ss:V_AL]
    mov edx, 0xA1000000
    jmp short compare
sametr:
    cld
    mov eax, [ss:V_TRAP]
    mov dword [ss:V_TRAP], 0
    mov ebx, [ss:V_TR]
    mov edx, 0x70000000
compare:
    inc dword [ss:V_N]
    mov ebp, [ss:V_SUM]
    rol ebp, 3
    add ebp, ebx
    mov [ss:V_SUM], ebp
    cmp eax, ebx
    je .same
    inc dword [ss:V_BAD]
    cmp dword [ss:V_BAD], 12
    ja .same
    or edx, [ss:V_N]
    shl ebx, 16
    or ebx, eax
    mov eax, edx
    out DATA_PORT, eax              ; A1 (SALC) or 70 (INTO) and the case's number
    mov eax, ebx
    out DATA_PORT, eax              ; expected, found
.same:
    ret

overflow:                           ; vector 4
    inc dword [ss:V_TRAP]
    iret
nothing:                            ; INT 60h
    iret

r_ret:
    ret
r_retn:
    ret 0
r_pop:
    pop dx
    jmp dx
r_leave:
    mov bp, sp
    push bp
    mov bp, sp
    leave
    ret
r_retl:
    nop
    nop
    nop
    ret

%macro NEARJ 1
    mov dx, %1
    jmp dx
%endmacro
%macro MEMJ 1
    mov word [V_PTR], %1
    jmp [V_PTR]
%endmacro
%macro FARJ 1
    jmp 0x1000:%1
%endmacro
%macro FARM 1
    mov word [V_PTR], %1
    mov word [V_PTR + 2], 0x1000
    jmp far [V_PTR]
%endmacro
%macro PUSHRET 1
    push word %1
    ret
%endmacro
%macro PUSHRETF 1
    push word 0x1000
    push word %1
    retf
%endmacro
%macro IRETJ 1
    pushf
    push word 0x1000
    push word %1
    iret
%endmacro
%macro CCALL 1
    mov dx, %1
    call dx
%endmacro
%macro MCALL 1
    mov word [V_PTR], %1
    call [V_PTR]
%endmacro
%macro TAKEN 1                      ; a jump that is taken whatever the flags
    jc %1
    jnc %1
%endmacro
%macro TAKENN 1
    jo near %1
    jno near %1
%endmacro
%macro NCALL 1
    call %1
%endmacro
%macro LOOPJ 1
    loop %1
%endmacro
%macro CXJ 1
    mov cx, 0
    jcxz %1
%endmacro

start:
    cli
    cld
    mov ax, SEG_STACK
    mov ss, ax
    mov sp, 0x7E00
    mov dword [ss:V_SUM], 0
    mov dword [ss:V_BAD], 0
    mov dword [ss:V_N], 0
    mov dword [ss:V_TRAP], 0
    mov dword [ss:V_PASS], 3
    xor ax, ax
    mov ds, ax
    mov word [4 * 4], overflow
    mov word [4 * 4 + 2], cs
    mov word [0x60 * 4], nothing
    mov word [0x60 * 4 + 2], cs
    mov ax, SEG_D
    mov ds, ax
    mov es, ax
    fninit

again:
    mov dword [ss:V_FL], 0x0002
next_flags:
    call block1
    call block2
    call block3
    call block4
    call block5
    call block6
    mov eax, [ss:V_FL]              ; CF OF: 00, 01, 10, 11
    cmp ax, 0x0803
    je pass_done
    mov bx, 0x0003
    cmp ax, 0x0002
    je .set
    mov bx, 0x0802
    cmp ax, 0x0003
    je .set
    mov bx, 0x0803
.set:
    mov [ss:V_FL], bx
    jmp near next_flags
pass_done:
    dec dword [ss:V_PASS]
    jnz near again

    mov eax, [ss:V_SUM]
    out DATA_PORT, eax
    mov eax, [ss:V_BAD]
    out DATA_PORT, eax
    mov eax, [ss:V_N]
    out DATA_PORT, eax
    cmp dword [ss:V_BAD], 0
    jne failed
    mov al, 0x01
    out STATUS_PORT, al
    hlt
failed:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

block1:
    CASE nop
    CASE clc
    CASE stc
    CASE cmc
    CASE cld
    CASE std
    CASE sahf
    CASE lahf
    CASE add ax, bx
    CASE add ax, 1
    CASE add ax, dx
    CASE add dx, dx
    CASE sub ax, bx
    CASE sub dx, 1
    CASE cmp ax, dx
    CASE adc ax, 0
    CASE sbb ax, ax
    CASE and ax, bx
    CASE xor ax, ax
    CASE test ax, ax
    CASE inc ax
    CASE dec dx
    CASE inc eax
    CASE neg dx
    CASE not ax
    CASE add ax, [bx]
    CASE sub ax, [bx]
    CASE adc eax, [bx]
    CASE sbb al, [bx]
    CASE cmp ax, [bx]
    CASE cmp [bx], ax
    CASE test [bx], ax
    CASE xor eax, [bx]
    CASE add [bx], ax
    CASE add word [bx], 0x7FFF
    CASE sub [bx], eax
    CASE inc word [bx]
    CASE dec dword [bx + 8]
    CASE neg dword [bx + 8]
    CASE not word [bx]
    CASE mov ax, [bx]
    CASE mov eax, [bx + 3]
    CASE mov [bx], ax
    CASE mov word [bx], 5
    CASE mov [0x0300], ax
    CASE mov ax, [0x0300]
    CASE mov ax, bx
    CASE lea ax, [bx + si + 5]
    CASE movzx eax, byte [bx]
    CASE movsx eax, word [bx]
    CASE bswap eax
    CASE cbw
    CASE cwd
    ret

block2:
    CASE shl ax, 1
    CASE shl dx, 1
    CASE shr ax, 1
    CASE sar ax, 1
    CASE rol ax, 1
    CASE ror ax, 1
    CASE rcl ax, 1
    CASE rcr ax, 1
    CASE shl ax, cl
    CASE shl ax, 3
    CASE shr ax, 4
    CASE rcr ax, 3
    CASE shl word [bx], 1
    CASE sar dword [bx], 4
    CASE shld ax, dx, 4
    CASE shrd ax, dx, cl
    CASE bt ax, 3
    CASE bt word [bx], 0
    CASE bts ax, 4
    CASE btr word [bx], 0
    CASE bsf ax, dx
    CASE bsr ax, [bx]
    CASE mul bl
    CASE mul dx
    CASE imul ax, bx
    CASE imul ax, dx, 9
    CASE imul eax, [bx]
    CASE imul cl
    CASE aaa
    CASE aas
    CASE daa
    CASE das
    CASE aam
    CASE aad
    CASE setc al
    CASE seto [bx]
    CASE xchg ax, bx
    CASE xchg ax, [bx]
    CASE xadd ax, bx
    CASE xadd [bx], ax
    CASE cmpxchg [bx], dx
    CASE xlatb
    CASE in al, 0xEC
    CASE out DATA_PORT + 8, al
    CASE fnstsw ax
    CASE fld1
    CASE fninit
    CASE fld dword [bx + 0x0C]
    CASE fstp dword [bx + 0x20]
    CASE fnstcw [bx + 0x24]
    CASE fldcw [bx + 0x10]
    CASE fninit
    CASE fwait
    ret

%macro POPFS 0
    pushf
    popf
%endmacro
%macro POPIT 0
    push ax
    pop dx
%endmacro
%macro POPMEM 0
    push ax
    pop word [bx + 0x30]
%endmacro
%macro PUSHES 0
    push es
    pop es
%endmacro
%macro ENTERS 0
    enter 8, 0
    leave
%endmacro
%macro ENTER1 0
    enter 4, 1
    leave
%endmacro
%macro PUSHAS 0
    pusha
    popa
%endmacro
%macro PUSHADS 0
    pushad
    popad
%endmacro
%macro SPADD 0
    sub sp, 4
    add sp, 4
%endmacro
%macro TWOSAL 0
    salc
    salc
%endmacro
%macro REPCMP 0
    mov di, si
    repe cmpsb
%endmacro
%macro PUSHIMM 0
    push word 5
    pop cx
%endmacro
%macro PUSHMEM 0
    push word [bx]
    pop cx
%endmacro
%macro MOVES 0
    mov ax, es
    mov es, ax
%endmacro
%macro LESBX 0
    les dx, [bx + 0x14]
    push ds
    pop es
%endmacro
%macro STICLI 0
    sti
    cli
%endmacro
%macro REPN 0
    mov cx, 5
    repne scasb
%endmacro

block3:
    CASE POPFS
    CASE POPIT
    CASE POPMEM
    CASE PUSHES
    CASE ENTERS
    CASE ENTER1
    CASE PUSHAS
    CASE PUSHADS
    CASE SPADD
    CASE TWOSAL
    CASE PUSHIMM
    CASE PUSHMEM
    CASE MOVES
    CASE LESBX
    CASE STICLI
    CASE lodsb
    CASE lodsw
    CASE lodsd
    CASE stosb
    CASE stosd
    CASE movsb
    CASE movsd
    CASE scasb
    CASE cmpsw
    CASE rep movsb
    CASE rep movsd
    CASE rep stosb
    CASE rep stosd
    CASE rep lodsw
    CASE REPCMP
    CASE REPN
    CASE int 0x60
    CASE into
    CASE smsw ax
    CASE sgdt [bx + 0x40]
    RETS r_ret
    RETS r_retn
    RETS r_pop
    RETS r_leave
    RETS r_retl
    ret

; the same routines in both halves; BP is where they go back to (the jumps), or they return (the calls)
%macro STUBS 1
    align 16
%{1}_spal:
    nop
    jmp $+2
    nop
    nop
    salc
    jmp bp
%{1}_sptr:
    nop
    jmp $+2
    nop
    nop
    into
    jmp bp
    align 16
%{1}_al:
    salc
    jmp bp
    align 16
%{1}_tr:
    into
    jmp bp
    align 16
%{1}c_spal:
    nop
    jmp $+2
    nop
    nop
    salc
    ret
%{1}c_sptr:
    nop
    jmp $+2
    nop
    nop
    into
    ret
    align 16
%{1}c_al:
    salc
    ret
    align 16
%{1}c_tr:
    into
    ret
    align 16
%{1}f_spal:
    nop
    jmp $+2
    nop
    nop
    salc
    retf
%{1}f_sptr:
    nop
    jmp $+2
    nop
    nop
    into
    retf
    align 16
%{1}f_al:
    salc
    retf
    align 16
%{1}f_tr:
    into
    retf
%endmacro

; a jump to the routines of one half: %1 the half, %2 the form
%macro XJ 2
    call setup
    mov bp, %%r1
    %2 %{1}_spal
%%r1:
    call keepal
    call setup
    mov bp, %%r2
    %2 %{1}_sptr
%%r2:
    call keeptr
    call setup
    mov bp, %%r3
    %2 %{1}_al
%%r3:
    call sameal
    call setup
    mov bp, %%r4
    %2 %{1}_tr
%%r4:
    call sametr
%endmacro
%macro XC 2                         ; a call of them
    call setup
    %2 %{1}_spal
    call keepal
    call setup
    %2 %{1}_sptr
    call keeptr
    call setup
    %2 %{1}_al
    call sameal
    call setup
    %2 %{1}_tr
    call sametr
%endmacro
%macro FARC 1
    call 0x1000:%1
%endmacro
%macro FARCM 1
    mov word [V_PTR], %1
    mov word [V_PTR + 2], 0x1000
    call far [V_PTR]
%endmacro
%macro JNEAR 1
    jmp near %1
%endmacro
%macro BACKJ 1                      ; a jump backwards, near by: %1 the form
    jmp near %%go
    align 16
%%sa:
    nop
    jmp $+2
    nop
    nop
    salc
    jmp near %%r1
%%st:
    nop
    jmp $+2
    nop
    nop
    into
    jmp near %%r2
    align 16
%%al:
    salc
    jmp near %%r3
    align 16
%%tr:
    into
    jmp near %%r4
%%go:
    call setup
    %1 %%sa
    nop
%%r1:
    call keepal
    call setup
    %1 %%st
    nop
%%r2:
    call keeptr
    call setup
    %1 %%al
    nop
%%r3:
    call sameal
    call setup
    %1 %%tr
    nop
%%r4:
    call sametr
%endmacro
%macro JSHORT 1
    jmp short %1
%endmacro
%macro ALLX 1                       ; every jump, call and return to one half
    XJ %1, JNEAR
    XJ %1, TAKENN
    XJ %1, NEARJ
    XJ %1, MEMJ
    XJ %1, FARJ
    XJ %1, FARM
    XJ %1, PUSHRET
    XJ %1, PUSHRETF
    XJ %1, IRETJ
    XC %{1}c, NCALL
    XC %{1}c, CCALL
    XC %{1}c, MCALL
    XC %{1}f, FARC
    XC %{1}f, FARCM
%endmacro

    STUBS lo
block6:                             ; forwards and backwards near by, in the low half
    JCASE 1, jmp short
    JCASE 16, jmp short
    JCASE 1, jmp near
    JCASE 16, jmp near
    JCASE 1, TAKEN
    JCASE 16, TAKEN
    JCASE 16, TAKENN
    JCASE 16, LOOPJ
    JCASE 16, CXJ
    BACKJ JSHORT
    BACKJ JNEAR
    BACKJ TAKENN
    BACKJ NEARJ
    ret

    times 0x7A00 - ($ - $$) db 0x90
block4:                             ; from the low half to the high one, and inside the low one
    ALLX hi
    jmp near block4b
    times 0x7E80 - ($ - $$) db 0x90
block4b:
    ALLX lo
    ret
    align 16
    STUBS hi
block5:                             ; from the high half
    ALLX lo
    ALLX hi
    JCASE 16, jmp short
    JCASE 16, jmp near
    BACKJ JSHORT
    BACKJ JNEAR
    ret
