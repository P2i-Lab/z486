; P2i Lab: an instruction that faults (#GP, a memory operand past its segment's limit, real mode) right behind one that loads or
; changes a register: the older instruction is done, so the handler must find its result in the register (and the flags).
; The fault may come in the very clock in which the older load writes its register.
; Port E4, for each case: the register in the handler, the flags' low byte, the fault's IP less the case's own. BAD000nn after a failure.
; Status port E0: 01 pass, F1 a register without its value, F2 a wrong IP, F3 no fault, FE another fault.

BITS 16
org 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

start:
    cli
    mov ax, cs
    mov ds, ax
    mov ss, ax
    mov sp, 0x0F00
    xor ax, ax
    mov es, ax
    xor di, di
    mov bx, stubs
.vec:
    mov [es:di], bx
    mov [es:di + 2], cs
    add bx, 5
    add di, 4
    cmp di, 32*4
    jb .vec
    mov word [es:13*4], gp_handler
    mov byte [rounds], 4            ; the first round with cold caches, the others with everything in them
round:
    mov si, cases
next_case:
    mov di, [si]                    ; the case's code
    cmp di, 0
    je round_end
    mov [cur], si
    mov sp, 0x0F00
    mov bx, 0xFFFF
    mov bp, 0xFFFF
    mov eax, 0x11111111
    mov ecx, 0x22222222
    mov edx, 0x33333333
    cmp eax, [m1]                   ; the operands' lines in the cache
    cmp eax, [m2]
    cmp eax, [0x0F00]
    mov dword [0x0F00], 0x5AA5C33C
    jmp di

round_end:
    dec byte [rounds]
    jnz round
    cmp byte [bad], 0
    jne .failed
    mov al, 0x01
    out STATUS_PORT, al
    hlt
.failed:
    mov al, [bad]
    out STATUS_PORT, al
    hlt

; the case's table entry: code, the fault's IP, the expected EAX
gp_handler:
    mov [save_eax], eax
    pushf
    pop dx
    mov si, [cur]
    mov di, sp                      ; the frame: IP, CS, FLAGS
    mov cx, [ss:di]                 ; the fault's IP
    mov eax, [save_eax]
    out DATA_PORT, eax
    mov ax, [ss:di + 4]
    movzx eax, al
    out DATA_PORT, eax
    movzx eax, cx
    sub ax, [si]
    out DATA_PORT, eax
    mov eax, [save_eax]
    cmp eax, [si + 4]
    je .ok1
    mov al, 0xF1
    call report
.ok1:
    cmp cx, [si + 2]
    je .ok2
    mov al, 0xF2
    call report
.ok2:
    mov sp, 0x0F00
    add si, 8
    jmp next_case

report:                             ; AL: the failure
    mov [bad], al
    movzx eax, al
    or eax, 0xBAD00000
    out DATA_PORT, eax
    ret

nofault:
    mov al, 0xF3
    call report
    mov si, [cur]
    add si, 8
    mov sp, 0x0F00
    jmp next_case

stubs:
%assign n 0
%rep 32
    mov al, n
    jmp near other
%assign n n+1
%endrep
other:
    movzx eax, al
    or eax, 0xBADF0000
    out DATA_PORT, eax
    mov al, 0xFE
    out STATUS_PORT, al
    hlt

; CASE expected EAX, then the code; the fault is at the label .f
%macro CASE 1-*
%endmacro

align 16
c_a:    mov eax, [m1]
.f:     mov [bx], cx
        jmp nofault
align 16
c_b:    mov eax, [m1]
.f:     mov ecx, [bx]
        jmp nofault
align 16
c_c:    mov eax, [m1]
.f:     add [bx], cx
        jmp nofault
align 16
c_d:    add eax, [m2]
.f:     mov [bx], cx
        jmp nofault
align 16
c_e:    pop eax
.f:     mov [bx], cx
        jmp nofault
align 16
c_f:    mov al, [m1]
.f:     mov [bx], cx
        jmp nofault
align 16
c_g:    movzx eax, byte [m1]
.f:     mov [bx], cx
        jmp nofault
align 16
c_h:    shl eax, 1
.f:     mov [bx], cx
        jmp nofault
align 16
c_i:    mov eax, [m1]
        nop
.f:     mov [bx], cx
        jmp nofault
align 16
c_j:    mov eax, [m1]
        inc edx
        nop
.f:     mov [bx], cx
        jmp nofault
align 16
c_k:    mov edx, [m2]
        mov eax, [m1]
.f:     mov [bx], ecx
        jmp nofault
align 16
c_l:    mov eax, edx
.f:     mov [bx], cx
        jmp nofault
align 16
c_m:    mov eax, [m1]
.f:     push word [bx]
        jmp nofault
align 16
c_n:    mov eax, [m1]
.f:     inc word [bx]
        jmp nofault
align 16
c_o:    mov eax, [m1]
.f:     fstp dword [bx]
        jmp nofault
align 16
c_p:    mov eax, [m1]
.f:     fld dword [bx]
        jmp nofault
align 16
c_q:    mov eax, [m1]
.f:     cmp cx, [bx]
        jmp nofault
align 16
c_r:
        mov eax, [m1]
.f:     xchg cx, [bx]
        jmp nofault
align 16
c_s:    mov eax, [m1]
.f:     mov word [bx], 0x1234
        jmp nofault
align 16
c_t:    xor eax, [m2]
.f:     mov [bx], ecx
        jmp nofault
align 16
c_u:    movsx eax, word [m1]
.f:     mov [bx], cx
        jmp nofault

align 4
%macro ENT 3
    dw %1, %2
    dd %3
%endmacro
cases:
    ENT c_a, c_a.f, 0x89ABCDEF
    ENT c_b, c_b.f, 0x89ABCDEF
    ENT c_c, c_c.f, 0x89ABCDEF
    ENT c_d, c_d.f, 0x12345679
    ENT c_e, c_e.f, 0x5AA5C33C
    ENT c_f, c_f.f, 0x111111EF
    ENT c_g, c_g.f, 0x000000EF
    ENT c_h, c_h.f, 0x22222222
    ENT c_i, c_i.f, 0x89ABCDEF
    ENT c_j, c_j.f, 0x89ABCDEF
    ENT c_k, c_k.f, 0x89ABCDEF
    ENT c_l, c_l.f, 0x33333333
    ENT c_m, c_m.f, 0x89ABCDEF
    ENT c_n, c_n.f, 0x89ABCDEF
    ENT c_o, c_o.f, 0x89ABCDEF
    ENT c_p, c_p.f, 0x89ABCDEF
    ENT c_q, c_q.f, 0x89ABCDEF
    ENT c_r, c_r.f, 0x89ABCDEF
    ENT c_s, c_s.f, 0x89ABCDEF
    ENT c_t, c_t.f, 0x10325479
    ENT c_u, c_u.f, 0xFFFFCDEF
    dw 0, 0

align 4
m1:     dd 0x89ABCDEF
m2:     dd 0x01234568
save_eax: dd 0
cur:    dw 0
rounds: db 0
bad:    db 0
