; P2i Lab: what the instruction before a page fault has done stays done. Each case is an instruction X and, right behind it, an instruction
; S whose operand lies in a page that is absent, or that may not be written (CR0.WP): stores, loads, a read-modify-write, pushes of memory,
; x87 loads and stores. A first run has X and a jump: at the fault every register, the flags, the operands, the stack and the x87 state
; must be those of that run, the fault's EIP S's own. Protected mode, paging, 32-bit code, CPL 0. Round 1: caches and TLB warm; round 2: cold.
; Port E4: at the end the number of runs; for a difference BAD00000 + the case's number (X * number of S + S), the first differing byte
; of the state (0-35 registers and flags, 36-99 operands, 100-163 stack, 164... x87), both dwords. Status port E0: 01 pass, F1 a difference,
; F2 a wrong EIP, F3 no fault, F4 a wrong address, FE another fault.

BITS 32
org 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CB          equ 0x00010000              ; the code segment's base
PT          equ 0x00001000              ; the page table (cr3 = 0)
CODE1       equ 0x00051040              ; X and the jump
CODE2       equ 0x00051140              ; X, S and the jump
PABS        equ 0x00055000              ; an absent page
PRO         equ 0x00056000              ; a page that may be read only
V           equ 0x00040000
M1          equ V + 0x100
STK         equ V + 0x3000
WSTK        equ V + 0x5000
IDT         equ V + 0x6000
STA         equ V + 0x800
STB         equ V + 0xA00
STBYTES     equ 36 + 64 + 64 + 108 + 4
cur         equ V + 0x00
phase       equ V + 0x04
rounds      equ V + 0x08
runs        equ V + 0x0C
bad         equ V + 0x10
target      equ V + 0x14
okptr       equ V + 0x18
place       equ V + 0x1C
ipwant      equ V + 0x20
flt_ip      equ V + 0x24
m2          equ M1 + 4
m3          equ M1 + 8
m4          equ M1 + 12
m5          equ M1 + 16
m6          equ M1 + 24
m7          equ M1 + 36
m_src       equ M1 + 40
m_dst       equ M1 + 48

times 0x400 db 0x90
start:
    cli
    cld
    lgdt [cs:gdtr]
    mov esp, WSTK
    mov edi, IDT
    mov ecx, 32
    mov ebx, stubs
.vec:
    mov eax, ebx
    and eax, 0xFFFF
    or eax, 0x00080000
    stosd
    mov eax, ebx
    and eax, 0xFFFF0000
    or eax, 0x8E00
    stosd
    add ebx, 5
    loop .vec
    mov eax, handler
    and eax, 0xFFFF
    or eax, 0x00080000
    mov [IDT + 14*8], eax
    lidt [cs:idtr]
    mov dword [rounds], 2
    mov dword [runs], 0
    mov dword [bad], 0
    mov dword [okptr], okrun
round:
    mov dword [cur], 0
next_case:
    mov eax, [cur]
    cmp eax, NX
    je round_end
    mov dword [place], 0
next_place:
    mov dword [phase], 0
    ; X's copy: X, the jump; then, for the second run, X, S, the jump
    mov eax, [cur]
    mov esi, [cs:eax*8 + xtab]
    mov ebx, [cs:eax*8 + xtab + 4]      ; its length
    mov edi, CODE1
    lea eax, [edi - CB]
    mov [target], eax
    add esi, CB
    mov ecx, ebx
    rep movsb
    mov word [edi], 0x25FF
    mov dword [edi + 2], okptr
    mov eax, [cur]
    mov esi, [cs:eax*8 + xtab]
    add esi, CB
    mov edi, CODE2
    mov ecx, ebx
    rep movsb
    lea eax, [edi - CB]
    mov [ipwant], eax                   ; S's address
    mov eax, [place]
    mov esi, [cs:eax*8 + stab]
    mov ecx, [cs:eax*8 + stab + 4]
    add esi, CB
    rep movsb
    mov word [edi], 0x25FF
    mov dword [edi + 2], okptr
    mov dword [PT + (PABS >> 12) * 4], 0
    mov dword [PT + (PRO >> 12) * 4], PRO | 5
    mov eax, cr3
    mov cr3, eax
run:
    mov esi, CB + m_init
    mov edi, M1
    mov ecx, 16
    rep movsd
    mov esi, CB + m_init
    mov edi, STK - 32
    mov ecx, 16
    rep movsd
    inc dword [runs]
    cmp dword [rounds], 1
    jne .warm
    mov eax, cr3
    mov cr3, eax
    wbinvd
.warm:
    fninit
    fld dword [cs:f3]
    fld dword [cs:f2]
    fld dword [cs:f1]
    mov esp, STK
    mov ebx, M1
    mov ebp, M1
    mov eax, 0x11223344
    mov ecx, 0x00000105
    mov edx, 0x8899AABB
    mov esi, m_src
    mov edi, m_dst
    cmp eax, 0x11223345                 ; CF = 1, SF = 1, AF = 1
    jmp [target]

; ---- behind the jump: the next page was there
okrun:
    mov [STA + 0], eax
    mov [STA + 4], ecx
    mov [STA + 8], edx
    mov [STA + 12], ebx
    mov [STA + 16], esp
    mov [STA + 20], ebp
    mov [STA + 24], esi
    mov [STA + 28], edi
    mov esp, WSTK
    pushfd
    pop dword [STA + 32]
    cld
    cmp dword [phase], 0
    jne nofault
    mov edi, STA + 36
    call keep
    mov dword [phase], 1
    mov dword [target], CODE2 - CB
    jmp run

; ---- the page fault
handler:
    mov [STB + 0], eax
    mov [STB + 4], ecx
    mov [STB + 8], edx
    mov [STB + 12], ebx
    mov [STB + 20], ebp
    mov [STB + 24], esi
    mov [STB + 28], edi
    cld
    mov eax, [esp + 4]
    mov [flt_ip], eax
    cmp dword [phase], 1
    jne first_fault
    mov eax, [esp + 12]
    mov [STB + 32], eax
    lea eax, [esp + 16]
    mov [STB + 16], eax
    mov esp, WSTK
    mov edi, STB + 36
    call keep
    mov eax, [flt_ip]
    cmp eax, [ipwant]
    je .ipok
    mov al, 0xF2
    xor ebx, ebx
    mov esi, flt_ip
    mov edi, ipwant
    call report
    jmp case_done
.ipok:
    mov eax, cr2
    and eax, 0xFFFFF000
    cmp eax, PABS
    je .crok
    cmp eax, PRO
    je .crok
    mov al, 0xF4
    xor ebx, ebx
    mov esi, flt_ip
    mov edi, ipwant
    call report
.crok:
    ; the fault's frame, sixteen bytes, stands in the stack's copy below the program's ESP
    mov eax, [STB + 16]
    sub eax, STK - 32 + 16
    lea esi, [STA + 36 + 64 + eax]
    lea edi, [STB + 36 + 64 + eax]
    movsd
    movsd
    movsd
    movsd
    ; the flags' RF is the fault's
    and dword [STA + 32], 0xFFFEFFFF
    and dword [STB + 32], 0xFFFEFFFF
    mov esi, STA
    mov edi, STB
    mov ecx, STBYTES / 4
    repe cmpsd
    je case_done
    sub esi, 4
    sub edi, 4
    lea ebx, [esi - STA]
    mov al, 0xF1
    call report
case_done:
    mov eax, [place]
    inc eax
    mov [place], eax
    cmp eax, NPL
    jne next_place
    inc dword [cur]
    jmp next_case

round_end:
    dec dword [rounds]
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

first_fault:
    mov al, 0xFD
    xor ebx, ebx
    mov esi, flt_ip
    mov edi, ipwant
    call report
    jmp case_done

nofault:
    mov al, 0xF3
    xor ebx, ebx
    mov esi, flt_ip
    mov edi, ipwant
    call report
    jmp case_done

keep:                                   ; the operands, the stack and the x87 to ES:EDI
    mov esi, M1
    mov ecx, 16
    rep movsd
    mov esi, STK - 32
    mov ecx, 16
    rep movsd
    fnsave [edi]
    mov dword [edi + 108], 0
    ; the x87's last instruction and operand addresses are compared too; the reserved halves are not
    and dword [edi], 0xFFFF
    and dword [edi + 4], 0xFFFF
    and dword [edi + 8], 0xFFFF
    and dword [edi + 24], 0xFFFF
    mov eax, [edi + 12]                 ; X's own address: the two copies stand CODE2 - CODE1 apart
    sub eax, CODE2 - CB
    cmp eax, 0x40
    jae .first
    sub dword [edi + 12], CODE2 - CODE1
.first:
    ret

report:                                 ; AL: the failure, EBX: the state's byte, ESI and EDI: where
    mov [bad], al
    imul eax, [cur], NPL
    add eax, [place]
    or eax, 0xBAD00000
    out DATA_PORT, eax
    mov eax, ebx
    out DATA_PORT, eax
    mov eax, [esi]
    out DATA_PORT, eax
    mov eax, [edi]
    out DATA_PORT, eax
    ret

stubs:
%rep 32
    call near other
%endrep
other:
    pop eax
    sub eax, stubs + 5
    xor edx, edx
    mov ecx, 5
    div ecx
    or eax, 0xFE000000
    out DATA_PORT, eax
    mov eax, [cur]
    out DATA_PORT, eax
    mov eax, [place]
    out DATA_PORT, eax
    mov al, 0xFE
    out STATUS_PORT, al
    hlt

align 4
gdt:
    dd 0, 0
    dd 0x0000FFFF, 0x00CF9A01            ; 08: code, base 10000h
    dd 0x0000FFFF, 0x00CF9200            ; 10: data, base 0
gdtr:
    dw 3*8 - 1
    dd CB + gdt
align 4
idtr:
    dw 32*8 - 1
    dd IDT
align 4
f1:     dd 3.25
f2:     dd -1.75
f3:     dd 100.5
m_init: dd 0x89ABCDEF, 0x01234568, 0x7FFFFFFF, 0x40490FDB, 0x54442D18, 0x400921FB, 0x2168C235, 0xC90FDAA2
        dd 0x00004000, 0x0000127F, 0x0F1E2D3C, 0x4B5A6978, 0x8796A5B4, 0xC3D2E1F0, 0xA5A55A5A, 0x3C3CC3C3

%assign cn 0
%macro X 1-*
x_%[cn]:
    %{1:1}
%if %0 > 1
    %{2:2}
%endif
xe_%[cn]:
%assign cn cn+1
%endmacro

    X {mov eax, [M1]}
    X {mov ax, [M1]}
    X {mov al, [M1]}
    X {mov ah, [M1 + 1]}
    X {mov eax, [ebx]}
    X {mov edx, [ebx + 4]}
    X {mov eax, [ebp]}
    X {add eax, [m2]}
    X {add eax, [ebx]}
    X {adc ecx, [m2]}
    X {sbb dx, [m2]}
    X {cmp eax, [M1]}
    X {cmp [ebx], eax}
    X {test [M1], eax}
    X {cmp dword [ebx], 5}
    X {xor ax, [M1]}
    X {sub ch, [M1 + 2]}
    X {movzx eax, byte [ebx]}
    X {movsx edx, word [M1]}
    X {movsx cx, byte [M1 + 3]}
    X {mov eax, [M1 + 1]}
    X {mov eax, [M1 + 14]}
    X {pop eax}
    X {pop cx}
    X {push eax}
    X {push dword 0x55667788}
    X {push dword [ebx]}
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
    X {rcr eax, 1}
    X {shld eax, edx, 4}
    X {shl dword [m3], 1}
    X {imul eax, ecx}
    X {imul ecx, [M1], 7}
    X {mul ecx}
    X {neg eax}
    X {lea esi, [edx + ecx*2 + 4]}
    X {xchg eax, ecx}
    X {xchg eax, [m3]}
    X {bswap eax}
    X {cdq}
    X {setc al}
    X {bt eax, 3}
    X {bts [m3], ecx}
    X {bsf ecx, [M1]}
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
    X {pushfd}
    X {xor edx, edx}, {div ecx}
    X {cbw}
    X {fld dword [m4]}
    X {fld dword [ebx + 12]}
    X {fadd dword [m4]}
    X {fmul dword [m4 + 1]}
    X {fild dword [M1]}
    X {fild word [M1]}
    X {fld qword [m5]}
    X {fadd qword [m5]}
    X {fld tword [m6]}
    X {fadd st0, st1}
    X {fmulp st1, st0}
    X {fxch st1}
    X {fxch st1}, {fadd st2, st0}
    X {fchs}
    X {fld st1}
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
    X {fld dword [m4]}, {fadd dword [m4]}
    X {mov eax, [M1]}, {mov edx, [m2]}
    X {mov eax, [M1]}, {add edx, eax}
    X {pop eax}, {pop ecx}
    X {add eax, [M1]}, {adc edx, [m2]}
    X {shl eax, 2}, {mov ecx, [M1]}
    X {mov eax, [M1]}, {shl edx, 2}
    X {fld dword [m4]}, {mov eax, [M1]}
    X {fadd st0, st1}, {mov eax, [M1]}
    X {mov eax, [M1]}, {fadd st0, st1}
    X {mov [m3], eax}, {mov edx, [m2]}
    X {push eax}, {mov edx, [m2]}

NX equ cn

%assign sn 0
%macro S 1+
s_%[sn]:
    %1
se_%[sn]:
%assign sn sn+1
%endmacro
    S mov [PABS + 8], ecx
    S mov [PABS + 9], cx
    S mov byte [PRO + 3], 0x77
    S mov dword [PRO + 4], 0x01020304
    S mov ecx, [PABS + 16]
    S add eax, [PABS + 16]
    S add [PRO + 8], ecx
    S push dword [PABS + 4]
    S mov [PABS + 0xFFC + 2], edx
    S fld dword [PABS + 12]
    S fld qword [PABS + 12]
    S fst dword [PRO + 12]
    S xchg [PRO + 2], cl
NPL equ sn
align 4
stab:
%assign k 0
%rep sn
    dd s_%[k], se_%[k] - s_%[k]
%assign k k+1
%endrep
xtab:
%assign k 0
%rep cn
    dd x_%[k], xe_%[k] - x_%[k]
%assign k k+1
%endrep
