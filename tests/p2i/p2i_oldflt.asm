; P2i Lab: what the instruction before a faulting one has done stays done. Each case is an instruction X and, right behind it, a store S
; whose operand lies past its segment's limit (#GP or #SS, real mode). The same code runs with a good address and with the bad one:
; every register, the flags, the memory it writes, its stack and the whole x87 state must be the same behind the good store and in the
; fault's handler (whose return address is S: the program goes on from there).
; Port E4: at the end the number of runs; for a difference BAD00000 + the case's number, the first differing byte of the state, both dwords.
; Status port E0: 01 pass, F1 a difference, F2 a wrong IP, F3 no fault, FE another fault.

BITS 16
org 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
STACK       equ 0x7E00
STBYTES     equ 36 + 64 + 64 + 94 + 2      ; registers and flags, the operands, the stack, FNSAVE's image, two bytes more

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov ss, ax
    mov sp, STACK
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
    mov word [es:13*4], handler
    mov word [es:12*4], handler
    mov eax, cr0
    and al, 0xF3                    ; EM = TS = 0
    mov cr0, eax
    mov byte [rounds], 3
round:
    mov si, cases
next_case:
    mov [cur], si
    cmp word [si], 0
    je round_end
    mov byte [phase], 0
    jmp run
; ---- the state's start, then the case
run:
    push cs
    pop ds
    push cs
    pop es
    mov si, m_init
    mov di, m1
    mov cx, 16
    rep movsd                       ; 64 bytes of operands
    mov si, m_init
    mov di, STACK - 32
    mov cx, 16
    rep movsd                       ; 64 bytes of stack around SP
    inc dword [runs]
    cmp byte [rounds], 1
    jne .warm
    wbinvd                          ; the last round with cold caches
.warm:
    fninit
    fld dword [f3]
    fld dword [f2]
    fld dword [f1]
    mov sp, STACK
    mov bx, scratch
    mov bp, scratch
    cmp byte [phase], 0
    je .good
    mov bx, 0xFFFF
    mov bp, 0xFFFF
.good:
    mov si, [cur]
    mov ax, [si]
    mov [target], ax
    mov eax, 0x11223344
    mov ecx, 0x00000105
    mov edx, 0x8899AABB
    mov esi, m_src
    mov edi, m_dst
    cmp eax, 0x11223345             ; CF = 1, SF = 1, AF = 1
    jmp [target]

; ---- behind the good store
okrun:
    mov [st_a + 0], eax
    mov [st_a + 4], ecx
    mov [st_a + 8], edx
    mov [st_a + 12], ebx
    mov [st_a + 16], esp
    mov [st_a + 20], ebp
    mov [st_a + 24], esi
    mov [st_a + 28], edi
    mov sp, 0x7C00
    pushf
    pop word [cs:st_a + 32]
    push cs
    pop ds
    push cs
    pop es
    cld
    mov word [st_a + 34], 0
    mov word [st_a + 12], 0         ; BX and BP are the two addresses
    mov word [st_a + 20], 0
    cmp byte [phase], 0
    jne nofault
    mov di, st_a + 36
    call keep
    mov byte [phase], 1
    jmp run

; ---- the fault
handler:
    mov [cs:st_b + 0], eax
    mov [cs:st_b + 4], ecx
    mov [cs:st_b + 8], edx
    mov [cs:st_b + 12], ebx
    mov [cs:st_b + 20], ebp
    mov [cs:st_b + 24], esi
    mov [cs:st_b + 28], edi
    push cs
    pop ds
    push cs
    pop es
    cld
    mov bp, sp                      ; IP, CS, FLAGS
    mov ax, [bp]
    mov [flt_ip], ax
    mov ax, [bp + 4]
    mov [st_b + 32], ax
    mov word [st_b + 34], 0
    mov eax, esp
    add ax, 6
    mov [st_b + 16], eax
    mov word [st_b + 12], 0
    mov word [st_b + 20], 0
    ; what the fault's frame put on the stack is not the program's
    mov eax, [bp]
    mov [frame], eax
    mov sp, 0x7C00
    mov di, st_b + 36
    call keep
    ; the fault's address: the case's second word
    mov si, [cur]
    mov ax, [si + 2]
    cmp ax, [flt_ip]
    je .ipok
    mov al, 0xF2
    mov bx, 0
    call report
.ipok:
    ; the frame's six bytes and the handler's own PUSH CS stand in the stack's copy below the program's SP: the same bytes in both copies
    mov ax, [st_b + 16]
    sub ax, STACK - 32 + 8
    mov si, st_a + 36 + 64
    mov di, st_b + 36 + 64
    add si, ax
    add di, ax
    movsd
    movsd
    mov si, st_a
    mov di, st_b
    mov cx, STBYTES / 4
    repe cmpsd
    je case_done
    sub si, 4
    sub di, 4
    mov bx, si
    sub bx, st_a
    mov al, 0xF1
    call report
case_done:
    mov si, [cur]
    add si, 4
    jmp next_case

round_end:
    dec byte [rounds]
    jnz round
    mov eax, [runs]
    out DATA_PORT, eax
    mov al, [bad]
    cmp al, 0
    jne .failed
    mov al, 0x01
.failed:
    out STATUS_PORT, al
    hlt

nofault:
    mov al, 0xF3
    mov bx, 0
    call report
    jmp case_done

keep:                               ; the operands, the stack and the x87 to ES:DI
    mov si, m1
    mov cx, 16
    rep movsd
    mov si, STACK - 32
    mov cx, 16
    rep movsd
    fnsave [di]
    mov word [di + 94], 0
    ret

report:                             ; AL: the failure, BX: the state's byte, SI and DI: where
    mov [bad], al
    push si
    push di
    mov si, [cur]
    sub si, cases
    shr si, 2
    movzx eax, si
    or eax, 0xBAD00000
    out DATA_PORT, eax
    movzx eax, bx
    out DATA_PORT, eax
    pop di
    pop si
    mov eax, [si]
    out DATA_PORT, eax
    mov eax, [di]
    out DATA_PORT, eax
    ret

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

; ---- the cases: X (one or two lines), each behind the five stores
%assign cn 0
%macro X 1-*
%assign s 0
%rep 5
align 16, db 0x90
c_%[cn]:
    %{1:1}
%if %0 > 1
    %{2:2}
%endif
f_%[cn]:
%if s = 0
    mov [bx], cx
%elif s = 1
    mov [bx], ecx
%elif s = 2
    mov word [bx], 0x5678
%elif s = 3
    mov dword [bx], 0x12345678
%else
    mov [bp], dx
%endif
    jmp okrun
%assign s s+1
%assign cn cn+1
%endrep
%endmacro

    X {mov eax, [m1]}
    X {mov ax, [m1]}
    X {mov al, [m1]}
    X {mov ah, [m1 + 1]}
    X {add eax, [m2]}
    X {adc ecx, [m2]}
    X {sbb dx, [m2]}
    X {cmp eax, [m1]}
    X {test [m1], eax}
    X {xor ax, [m1]}
    X {add al, [m1]}
    X {sub ch, [m1 + 2]}
    X {movzx eax, byte [m1]}
    X {movsx edx, word [m1]}
    X {movsx cx, byte [m1 + 3]}
    X {mov eax, [m1 + 1]}
    X {mov eax, [m1 + 14]}
    X {pop eax}
    X {pop cx}
    X {push eax}
    X {push dword 0x55667788}
    X {push word [m1]}
    X {add [m3], eax}
    X {inc dword [m3]}
    X {neg word [m3]}
    X {mov [m3], eax}
    X {mov byte [m3 + 1], 0x5C}
    X {inc edx}
    X {add eax, ecx}
    X {sbb ecx, ecx}
    X {shl eax, 3}
    X {shr cx, 1}
    X {sar edx, cl}
    X {rol eax, cl}
    X {rcr eax, 1}
    X {shld eax, edx, 4}
    X {shl dword [m3], 1}
    X {imul eax, ecx}
    X {imul ecx, [m1], 7}
    X {mul ecx}
    X {neg eax}
    X {not ecx}
    X {lea esi, [edx + ecx*2 + 4]}
    X {xchg eax, ecx}
    X {xchg eax, [m3]}
    X {bswap eax}
    X {cdq}
    X {setc al}
    X {bt eax, 3}
    X {bts [m3], cx}
    X {bsf ecx, [m1]}
    X {cmpxchg [m3], ecx}
    X {xadd [m3], eax}
    X {movsd}
    X {lodsd}
    X {stosd}
    X {scasd}
    X {cmpsb}
    X {sahf}
    X {lahf}
    X {stc}
    X {cmc}
    X {pushf}
    X {mov es, cx}
    X {mov ax, cs}
    X {daa}
    X {aad}
    X {xor edx, edx}, {div ecx}
    X {cbw}
    X {fld dword [m4]}
    X {fadd dword [m4]}
    X {fmul dword [m4 + 1]}
    X {fild dword [m1]}
    X {fild word [m1]}
    X {fld qword [m5]}
    X {fadd qword [m5]}
    X {fld tword [m6]}
    X {fadd st0, st1}
    X {fmulp st1, st0}
    X {fxch st1}
    X {fxch st1}, {fadd st2, st0}
    X {fchs}
    X {fld st1}
    X {fld1}
    X {fcom st1}
    X {fcomp dword [m4]}
    X {fstp dword [m3]}
    X {fst qword [m3]}
    X {fistp dword [m3]}
    X {fnstsw ax}
    X {fnstcw [m3]}
    X {fldcw [m7]}
    X {fdiv st0, st2}
    X {fsqrt}
    X {fincstp}
    X {ffree st1}
    X {fld dword [m4]}, {fadd dword [m4]}
    X {mov eax, [m1]}, {mov edx, [m2]}
    X {mov eax, [m1]}, {add edx, eax}
    X {pop eax}, {pop ecx}
    X {add eax, [m1]}, {adc edx, [m2]}
    X {shl eax, 2}, {mov ecx, [m1]}
    X {mov eax, [m1]}, {shl edx, 2}
    X {fld dword [m4]}, {mov eax, [m1]}
    X {fadd st0, st1}, {mov eax, [m1]}
    X {mov eax, [m1]}, {fadd st0, st1}

align 4
%assign k 0
cases:
%rep cn
    dw c_%[k], f_%[k]
%assign k k+1
%endrep
    dw 0, 0

align 16
m_init: dd 0x89ABCDEF, 0x01234568, 0x7FFFFFFF, 0x40490FDB, 0x54442D18, 0x400921FB, 0x2168C235, 0xC90FDAA2
        dd 0x00004000, 0x0000127F, 0x0F1E2D3C, 0x4B5A6978, 0x8796A5B4, 0xC3D2E1F0, 0xA5A55A5A, 0x3C3CC3C3
align 16
m1:     dd 0
m2:     dd 0
m3:     dd 0
m4:     dd 0
m5:     dd 0, 0
m6:     dd 0, 0, 0
m7:     dd 0
m_src:  dd 0, 0
m_dst:  dd 0, 0, 0, 0
f1:     dd 1.5
f2:     dd 2.25
f3:     dd 3.125
runs:   dd 0
frame:  dd 0
cur:    dw 0
target: dw 0
flt_ip: dw 0
phase:  db 0
rounds: db 0
bad:    db 0
align 16
scratch: times 4 dd 0
align 16
st_a:   times STBYTES + 8 db 0
align 16
st_b:   times STBYTES + 8 db 0
