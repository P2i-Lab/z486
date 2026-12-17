; p2i_salc.asm - P2i Lab, 2026-12-17: SALC (D6, AL = CF ? FFh : 0) and what takes AL up at once (real mode)
;
; SALC writes AL in the word behind its conditional end (a delay slot): the next instruction gets AL from there, also as an
; address. Each use runs right behind SALC, one instruction later, and spaced out; registers, flags and the memory written
; must be the same, with CF clear and set, three passes (the kept decoded lines of the Fast core from the second one on).
; The flags must not change (SALC changes none). Port E4: a checksum of every result, the cases that differ (0), the number of
; cases. Port E0: 01 passed, FF failed.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

SEG_D     equ 0x2000
SEG_STACK equ 0x7000
V_SUM     equ 0x8000                ; SS-relative
V_BAD     equ 0x8004
V_N       equ 0x8008
V_REF     equ 0x8010                ; EAX EBX ECX EDX ESI EDI, flags, the memory word
V_GOT     equ 0x8040                ; EAX, EBX of the run compared

%macro SETUP 1                      ; the same state for each run, CF = %1
    call setup%1
%endmacro
%macro KEEP 0                       ; the results into V_REF
    call keep
%endmacro
%macro SAME 0                       ; compares with V_REF, adds to the checksum
    call same
%endmacro

%macro ONE 2+                       ; CF, the use
    SETUP %1
    salc
    nop
    jmp $+2
    nop
    nop
    jmp $+2
    nop
    %2
    KEEP
    SETUP %1
    salc
    %2
    SAME
    SETUP %1
    salc
    nop
    %2
    SAME
    align 16
    SETUP %1
    jmp $+2                         ; SALC at a jump's target
    salc
    %2
    SAME
%endmacro

%macro USE 1+
    ONE 0, %1
    ONE 1, %1
%endmacro

%macro XLAT_BX 0
    xlatb
    mov bl, al
%endmacro
%macro PUSHPOP 0
    push eax
    pop ebx
%endmacro
%macro AHBH 0
    mov ah, al
    mov bh, ah
%endmacro
%macro SETJ 0
    test al, al
    jz %%z
    inc edx
%%z:
%endmacro
%macro TWICE 0
    salc
    mov ebx, [eax]
%endmacro
%macro LOOPD 0
    and eax, 3
    inc ax
    mov cx, ax
%%l:
    add ebx, ecx
    loop %%l
%endmacro

    jmp start
%macro SETUPR 1
setup%1:
    mov dword [0x0800], 0x5A5A5A5A
    mov dword [0x08FF], 0x5A5A5A5A
    mov eax, 0x00000400
    mov ebx, 0x11223344
    mov ecx, 0x00000010
    mov edx, 0x55667788
    mov esi, 0x00000020
    mov edi, 0x00000030
    cmp esi, edi
%if %1
    stc
%else
    clc
%endif
    ret
%endmacro
    SETUPR 0
    SETUPR 1
keep:
    pushfd
    mov [ss:V_REF], eax
    mov [ss:V_REF + 4], ebx
    mov [ss:V_REF + 8], ecx
    mov [ss:V_REF + 12], edx
    mov [ss:V_REF + 16], esi
    mov [ss:V_REF + 20], edi
    pop eax
    and eax, 0x0CD5
    mov [ss:V_REF + 24], eax
    mov eax, [0x0800]
    mov [ss:V_REF + 28], eax
    ret
same:
    mov [ss:V_GOT], eax
    mov [ss:V_GOT + 4], ebx
    pushfd
    push dword [0x0800]
    inc dword [ss:V_N]
    mov ebp, [ss:V_SUM]
    cmp eax, [ss:V_REF]
    jne .bad
    cmp ebx, [ss:V_REF + 4]
    jne .bad
    cmp ecx, [ss:V_REF + 8]
    jne .bad
    cmp edx, [ss:V_REF + 12]
    jne .bad
    cmp esi, [ss:V_REF + 16]
    jne .bad
    cmp edi, [ss:V_REF + 20]
    jne .bad
    add ebp, eax
    rol ebp, 5
    add ebp, ebx
    rol ebp, 5
    add ebp, ecx
    rol ebp, 5
    add ebp, edx
    pop eax
    cmp eax, [ss:V_REF + 28]
    jne .bad1
    rol ebp, 5
    add ebp, eax
    pop eax
    and eax, 0x0CD5
    cmp eax, [ss:V_REF + 24]
    jne .bad2
    rol ebp, 5
    add ebp, eax
    mov [ss:V_SUM], ebp
    ret
.bad:
    pop eax
.bad1:
    pop eax
.bad2:
    inc dword [ss:V_BAD]
    cmp dword [ss:V_BAD], 8         ; the first ones: number, EAX and EBX expected and found
    ja .quiet
    mov eax, [ss:V_N]
    or eax, 0xBAD00000
    out DATA_PORT, eax
    mov eax, [ss:V_REF]
    out DATA_PORT, eax
    mov eax, [ss:V_GOT]
    out DATA_PORT, eax
    mov eax, [ss:V_REF + 4]
    out DATA_PORT, eax
    mov eax, [ss:V_GOT + 4]
    out DATA_PORT, eax
.quiet:
    ret

start:
    cli
    cld
    mov ax, SEG_STACK
    mov ss, ax
    mov sp, 0x7FF0
    mov ax, SEG_D
    mov ds, ax
    mov es, ax
    xor ebx, ebx
    mov cx, 1024
    mov eax, 0x0F1E2D3C
fill:
    mov [bx], eax
    add eax, 0x9E3779B9
    rol eax, 7
    add bx, 4
    dec cx
    jnz fill
    mov dword [ss:V_SUM], 0
    mov dword [ss:V_BAD], 0
    mov dword [ss:V_N], 0
    mov word [ss:0x8030], 3

again:
    USE mov ebx, [eax]
    USE mov ebx, [eax + ecx]
    USE mov ebx, [ecx + eax]
    USE mov ebx, [ecx + eax * 2]
    USE mov ebx, [eax + eax + 1]
    USE mov bx, [eax + 0x10]
    USE mov bl, [eax]
    USE mov ax, [eax]
    USE mov al, [eax + esi]
    USE mov ah, [eax + esi]
    USE movzx ebx, byte [eax]
    USE movsx ebx, al
    USE movzx bx, al
    USE mov bl, al
    USE mov bh, al
    USE AHBH
    USE mov [eax + 0x400], ecx
    USE mov [0x0801], al
    USE mov [0x0802], ax
    USE mov [0x0800], eax
    USE add [0x0800], eax
    USE add ebx, [eax]
    USE add [eax + 0x400], ebx
    USE lea ebx, [eax + eax * 8 + 5]
    USE lea ebx, [esi + eax * 4 + 0x1234]
    USE add ebx, eax
    USE add bl, al
    USE adc eax, ebx
    USE sbb eax, eax
    USE sub ebx, eax
    USE xor eax, ebx
    USE cmp al, 0xFF
    USE test eax, 0x80
    USE SETJ
    USE xchg eax, ebx
    USE xchg al, bh
    USE xchg eax, [0x0800]
    USE inc al
    USE neg eax
    USE shl eax, 3
    USE shr ax, 5
    USE rcl al, 1
    USE shld ebx, eax, 9
    USE imul ebx, eax, 7
    USE mul cl
    USE cbw
    USE cwde
    USE bswap eax
    USE PUSHPOP
    USE push dword [eax]
    add sp, 4
    USE XLAT_BX
    USE TWICE
    USE LOOPD
    USE out DATA_PORT + 8, al
    dec word [ss:0x8030]
    jz near done
    jmp near again
done:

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
