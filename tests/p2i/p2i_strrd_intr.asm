; p2i_strrd_intr.asm - P2i Lab: REP MOVS and REP CMPS interrupted and restarted, real mode
; (lot r1, change "strrd", edit_r1_strrd.py, timing study 6 str-p1)
;
; With the source and the destination in different 4K pages, the changed core lets the word after
; every string read run in the read's resolve cycle. An interrupt between elements must still find
; ECX, ESI and EDI of one element boundary (the 486 restarts the string instruction at its first
; prefix: IP pushed = the instruction, ECX = the elements left, ESI / EDI advanced by the elements
; done; Intel i486 PRM, REP prefix), and the string must end as without interrupts.
; The bench raises INTR (vector 20h) 600 cycles after each request; the first request comes just
; before the REP, and the handler asks for up to five more. The handler checks each frame taken
; inside the REP: CS, IF in the pushed FLAGS, and ESI - ESI0 = EDI - EDI0 = (ECX0 - ECX) * size.
; Where the interrupts land depends on the core's speed, so nothing sent says where: per case
; 5A0000nn, ECX, ESI, EDI, EFLAGS & 0CD5h after the REP, the frame violations (0), 1 if at least
; one interrupt came inside the REP, and for MOVS the copy's mismatch count (0).
;   01  REP MOVSD, 4096 dwords, 20000h -> 30000h      03  REPE CMPSD over case 1's strings
;   02  REP MOVSB, 8000 bytes, 24000h -> 38000h       04  REPE CMPSW over case 2's strings
; Last: 5AFFFFFF and the fail mask. Status port E0: 01 when the mask is 0, FFh otherwise.

BITS 16
org 0

STATUS_PORT    equ 0xE0
DATA_PORT      equ 0xE4
SIGNAL_PORT    equ 0xE8
SIG_CYC_PORT   equ 0xEC
SIG_INSTR_PORT equ 0xF0
SIG_VEC_PORT   equ 0xF4
INTR_VECTOR    equ 0x20
FLAGMASK       equ 0x0CD5

SEG_A     equ 0x2000
SEG_B     equ 0x3000
SEG_STACK equ 0x7000
V_FAIL    equ 0x00                  ; SS-relative variables
V_IP      equ 0x04                  ; IP of the running case's REP instruction
V_N0      equ 0x08                  ; its ECX at the start
V_S0      equ 0x0C                  ; its ESI at the start
V_D0      equ 0x10                  ; its EDI at the start
V_SH      equ 0x14                  ; log2 of its element size
V_ARMS    equ 0x18                  ; further interrupt requests the handler may make
V_MID     equ 0x1C                  ; interrupts taken inside the REP
V_VIOL    equ 0x20                  ; frames found wrong

%macro SETF 1
    push dword %1
    popfd
%endmacro

%macro REPORT 1
    pushfd
    pop edx
    and edx, FLAGMASK
    mov eax, 0x5A000000 + %1
    out DATA_PORT, eax
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, esi
    out DATA_PORT, eax
    mov eax, edi
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
%endmacro

%macro EXPECT 5                     ; ECX, ESI, EDI, flags, case
    cmp ecx, %1
    jne %%bad
    cmp esi, %2
    jne %%bad
    cmp edi, %3
    jne %%bad
    cmp edx, %4
    jne %%bad
    jmp %%ok
%%bad:
    or dword [ss:V_FAIL], (1 << (%5))
%%ok:
%endmacro

%macro ARM 5                        ; REP label, ECX0, ESI0, EDI0, log2 size
    mov word [ss:V_IP], %1
    mov dword [ss:V_N0], %2
    mov dword [ss:V_S0], %3
    mov dword [ss:V_D0], %4
    mov dword [ss:V_SH], %5
    mov dword [ss:V_ARMS], 5
    mov dword [ss:V_MID], 0
    mov dword [ss:V_VIOL], 0
    mov esi, %3
    mov edi, %4
    mov ecx, %2
%endmacro

%macro AFTER 1                      ; after the REP (IF = 0 again): violations, "inside" flag
    mov dword [ss:V_ARMS], 0        ; no more requests; let a pending one land outside
    push ecx
    sti
    mov cx, 2000
%%drain:
    dec cx
    jnz %%drain
    cli
    pop ecx
    mov eax, [ss:V_VIOL]
    out DATA_PORT, eax
    test eax, eax
    jz %%v_ok
    or dword [ss:V_FAIL], (1 << (%1))
%%v_ok:
    xor eax, eax
    cmp dword [ss:V_MID], 0
    je %%none
    inc eax
%%none:
    out DATA_PORT, eax
    test eax, eax
    jnz %%m_ok
    or dword [ss:V_FAIL], (1 << ((%1) + 8))
%%m_ok:
%endmacro

start:
    cli
    cld
    mov ax, SEG_STACK
    mov ss, ax
    mov sp, 0xFFF0
    mov dword [ss:V_FAIL], 0
    mov dword [ss:V_ARMS], 0
    mov word [ss:V_IP], 0xFFFF

    xor ax, ax                      ; IVT entry 20h
    mov es, ax
    mov word [es:INTR_VECTOR * 4], irq_handler
    mov [es:INTR_VECTOR * 4 + 2], cs

    mov al, INTR_VECTOR             ; the bench: vector, 600-cycle delay, cycle mode
    out SIG_VEC_PORT, al
    xor ax, ax
    out SIG_INSTR_PORT, ax
    mov ax, 600
    out SIG_CYC_PORT, ax

    mov ax, SEG_A                   ; sources: SEG_A 0000-5FFF
    mov ds, ax
    xor bx, bx
    mov cx, 6144
    mov eax, 0x0F1E2D3C
fill:
    mov [bx], eax
    add eax, 0x9E3779B9
    rol eax, 7
    add bx, 4
    dec cx
    jnz fill

; ---- 01: REP MOVSD, 4096 dwords, 20000h -> 30000h ----
    mov ax, SEG_A
    mov ds, ax
    mov ax, SEG_B
    mov es, ax
    ARM c1_rep, 4096, 0x0000, 0x0000, 2
    SETF 0x00000202
    mov al, 1
    out SIGNAL_PORT, al
c1_rep:
    rep movsd
    cli
    REPORT 1
    EXPECT 0, 0x4000, 0x4000, 0, 1
    AFTER 1
    mov ax, SEG_A
    mov fs, ax
    mov ax, SEG_B
    mov gs, ax
    xor si, si
    xor di, di
    mov cx, 4096
    call cmp_dwords
    mov eax, edx
    out DATA_PORT, eax
    test edx, edx
    jz c1_ok
    or dword [ss:V_FAIL], (1 << 1)
c1_ok:

; ---- 02: REP MOVSB, 8000 bytes, 24000h -> 38000h ----
    mov ax, SEG_A
    mov ds, ax
    mov ax, SEG_B
    mov es, ax
    ARM c2_rep, 8000, 0x4000, 0x8000, 0
    SETF 0x00000202
    mov al, 1
    out SIGNAL_PORT, al
c2_rep:
    rep movsb
    cli
    REPORT 2
    EXPECT 0, 0x5F40, 0x9F40, 0, 2
    AFTER 2
    mov ax, SEG_A
    mov fs, ax
    mov ax, SEG_B
    mov gs, ax
    mov si, 0x4000
    mov di, 0x8000
    mov cx, 2000
    call cmp_dwords
    mov eax, edx
    out DATA_PORT, eax
    test edx, edx
    jz c2_ok
    or dword [ss:V_FAIL], (1 << 2)
c2_ok:

; ---- 03: REPE CMPSD over case 1's strings (all equal) ----
    mov ax, SEG_A
    mov ds, ax
    mov ax, SEG_B
    mov es, ax
    ARM c3_rep, 4096, 0x0000, 0x0000, 2
    SETF 0x00000202
    mov al, 1
    out SIGNAL_PORT, al
c3_rep:
    repe cmpsd
    cli
    REPORT 3
    EXPECT 0, 0x4000, 0x4000, 0x0044, 3
    AFTER 3

; ---- 04: REPE CMPSW over case 2's strings (all equal) ----
    mov ax, SEG_A
    mov ds, ax
    mov ax, SEG_B
    mov es, ax
    ARM c4_rep, 4000, 0x4000, 0x8000, 1
    SETF 0x00000202
    mov al, 1
    out SIGNAL_PORT, al
c4_rep:
    repe cmpsw
    cli
    REPORT 4
    EXPECT 0, 0x5F40, 0x9F40, 0x0044, 4
    AFTER 4

; ---- end ----
    mov eax, 0x5AFFFFFF
    out DATA_PORT, eax
    mov eax, [ss:V_FAIL]
    out DATA_PORT, eax
    test eax, eax
    jnz failed
    mov al, 0x01
    out STATUS_PORT, al
    hlt
failed:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

; INTR handler: IP, CS, FLAGS on the stack
irq_handler:
    push bp
    mov bp, sp
    push eax
    push ebx
    push edx
    mov ax, [bp + 2]                ; the pushed IP
    cmp ax, [ss:V_IP]
    jne .rearm                      ; outside the REP: nothing to check
    inc dword [ss:V_MID]
    mov ax, [bp + 4]                ; the pushed CS
    mov dx, cs
    cmp ax, dx
    jne .viol
    test word [bp + 6], 0x0200      ; IF in the pushed FLAGS
    jz .viol
    mov eax, [ss:V_N0]              ; bytes done = (ECX0 - ECX) << size
    sub eax, ecx
    jb .viol
    push cx
    mov cl, [ss:V_SH]
    shl eax, cl
    pop cx
    mov ebx, esi
    sub ebx, [ss:V_S0]
    cmp ebx, eax
    jne .viol
    mov ebx, edi
    sub ebx, [ss:V_D0]
    cmp ebx, eax
    jne .viol
    jmp .rearm
.viol:
    inc dword [ss:V_VIOL]
.rearm:
    cmp dword [ss:V_ARMS], 0
    je .done
    dec dword [ss:V_ARMS]
    mov al, 1
    out SIGNAL_PORT, al
.done:
    pop edx
    pop ebx
    pop eax
    pop bp
    iret

; EDX <- the number of dwords of FS:SI and GS:DI that differ, CX dwords
cmp_dwords:
    xor edx, edx
.loop:
    mov eax, [fs:si]
    cmp eax, [gs:di]
    je .same
    inc edx
.same:
    add si, 4
    add di, 4
    dec cx
    jnz .loop
    ret
