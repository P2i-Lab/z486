# gen_p2i_divedge.py OUT.asm : p2i_divedge, the divisions at the edge of their overflow. The expected checksums come from exact integer arithmetic here.
import sys, random
random.seed(20261217)
M = 0xFFFFFFFF
def rol(x, n): return ((x << n) | (x >> (32 - n))) & M
def cases(N, signed, want):
    top = 1 << (2 * N); full = 1 << N; half = 1 << (N - 1); s = set()
    if signed:
        D = [1, 2, 3, 5, 7, 16, half - 1, half - 2, half // 2, half // 2 + 1] + [random.randrange(1, half) for _ in range(6)]
        D = D + [-d for d in D] + [-half, 0]
        Q = [half - 2, half - 1, half, half + 1, full - 1, full, full + 1, 0, 1, half // 3]; Q = Q + [-q for q in Q] + [-half - 2]
    else:
        D = [0, 1, 2, 3, 5, 7, 16, half - 1, half, half + 1, full - 1, full - 2] + [random.randrange(1, full) for _ in range(8)]
        Q = [full - 2, full - 1, full, full + 1, half - 1, half, 0, 1, full // 3]
    for d in D:
        for q in Q:
            for r in (0, 1, -1, abs(d) - 1, random.randrange(0, abs(d) + 1)):
                for sg in ((1, -1) if signed else (1,)):
                    n = q * d + sg * r
                    if (-(top >> 1) <= n < (top >> 1)) if signed else (0 <= n < top): s.add((n, d))
        s.add((random.randrange(-(top >> 1), top >> 1) if signed else random.randrange(top), d))
    s = sorted(s); random.shuffle(s)
    edge = [(n, d) for n, d in s if signed and d and n < 0 and (n & (full - 1)) == 0 and (-n) >> N == abs(d)]        # the low part's 1 decides
    return (edge + [c for c in s if c not in set(edge)])[:want], len(edge)
def run(N, signed, n, d):                       # -> the values that the program adds, or None for an overflow
    half = 1 << (N - 1); full = 1 << N
    if d == 0: return None
    q = abs(n) // abs(d); q = -q if (n < 0) != (d < 0) else q; r = n - q * d
    if not ((-half <= q < half) if signed else (q < full)): return None
    q &= full - 1; r &= full - 1
    return [q | (r << N)] if N < 32 else [q, r]
G = []; out = []
for name, N, signed, want in (('div8', 8, 0, 420), ('idiv8', 8, 1, 700), ('div16', 16, 0, 420), ('idiv16', 16, 1, 700), ('div32', 32, 0, 420), ('idiv32', 32, 1, 700)):
    cs, ne = cases(N, signed, want); sm = 0; nde = 0
    for n, d in cs:
        v = run(N, signed, n, d)
        if v is None: v = [0xDE]; nde += 1
        for _ in range(2):                      # the register's form, then the memory's
            for x in v: sm = (rol(sm, 5) + x) & M
    G.append((name, N, signed, len(cs), sm, nde, ne)); t = []
    for n, d in cs:
        n &= (1 << (2 * N)) - 1; d &= (1 << N) - 1
        lo, hi = (n, 0) if N == 8 else (n & ((1 << N) - 1), n >> N)
        t.append('    dd 0x%X, 0x%X, 0x%X' % (lo, hi, d))
    out.append('t_%s:\n' % name + '\n'.join(t))
    print(name, len(cs), 'cases,', nde, 'overflows,', ne, 'where the low part alone decides, checksum %08X' % sm)
H = '''; p2i_divedge.asm - P2i Lab: DIV and IDIV of every size at the edge of their overflow: quotients around the largest and the
; smallest that fit, around twice that, dividends whose low part is 0, divisors 0, 1, the most negative one, and random ones;
; the divisor in a register, then in memory. Real mode; an overflow comes as interrupt 0.
; gen_p2i_divedge.py, seed 20261217: the expected checksums are exact integer arithmetic (quotient truncated towards 0, the
; remainder with the dividend's sign, an overflow when the quotient does not fit: -2^(N-1) does).
; Port E4: for each of the six kinds the checksum of its results, then the number of its overflows. Status E0: 01 all as
; expected, F1 not.
'''
B = H + '''BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

start:
    cli
    mov ax, cs
    mov ds, ax
    mov ax, 0x2800
    mov ss, ax
    mov sp, 0xFFF0
    xor ax, ax
    mov es, ax
    mov word [es:0], on_de
    mov [es:2], cs
    mov byte [bad], 0

; the cases of one table: %1 name, %2 instruction, %3 cases, %4 expected checksum, %5 expected overflows
%macro KIND8 5
    mov si, t_%1
    mov di, %3
    xor ebx, ebx
    xor ebp, ebp
%%case:
    mov ax, [si]
    mov cl, [si+8]
    mov word [back], %%de1
    %2 cl
    movzx eax, ax
    jmp short %%add1
%%de1:
    mov eax, 0xDE
    inc ebp
%%add1:
    rol ebx, 5
    add ebx, eax
    mov ax, [si]
    mov word [back], %%de2
    %2 byte [si+8]
    movzx eax, ax
    jmp short %%add2
%%de2:
    mov eax, 0xDE
%%add2:
    rol ebx, 5
    add ebx, eax
    add si, 12
    dec di
    jnz %%case
    KEND %4, %5
%endmacro
%macro KIND16 5
    mov si, t_%1
    mov di, %3
    xor ebx, ebx
    xor ebp, ebp
%%case:
    mov ax, [si]
    mov dx, [si+4]
    mov cx, [si+8]
    mov word [back], %%de1
    %2 cx
    shl edx, 16
    mov dx, ax
    mov eax, edx
    jmp short %%add1
%%de1:
    mov eax, 0xDE
    inc ebp
%%add1:
    rol ebx, 5
    add ebx, eax
    mov ax, [si]
    mov dx, [si+4]
    mov word [back], %%de2
    %2 word [si+8]
    shl edx, 16
    mov dx, ax
    mov eax, edx
    jmp short %%add2
%%de2:
    mov eax, 0xDE
%%add2:
    rol ebx, 5
    add ebx, eax
    add si, 12
    dec di
    jnz %%case
    KEND %4, %5
%endmacro
%macro KIND32 5
    mov si, t_%1
    mov di, %3
    xor ebx, ebx
    xor ebp, ebp
%%case:
    mov eax, [si]
    mov edx, [si+4]
    mov ecx, [si+8]
    mov word [back], %%de1
    %2 ecx
    rol ebx, 5
    add ebx, eax
    mov eax, edx
    jmp short %%add1
%%de1:
    mov eax, 0xDE
    inc ebp
%%add1:
    rol ebx, 5
    add ebx, eax
    mov eax, [si]
    mov edx, [si+4]
    mov word [back], %%de2
    %2 dword [si+8]
    rol ebx, 5
    add ebx, eax
    mov eax, edx
    jmp short %%add2
%%de2:
    mov eax, 0xDE
%%add2:
    rol ebx, 5
    add ebx, eax
    add si, 12
    dec di
    jnz %%case
    KEND %4, %5
%endmacro
%macro KEND 2
    mov eax, ebx
    out DATA_PORT, eax
    mov eax, ebp
    out DATA_PORT, eax
    cmp ebx, %1
    je %%sum_ok
    mov byte [bad], 1
%%sum_ok:
    cmp ebp, %2
    je %%num_ok
    mov byte [bad], 1
%%num_ok:
%endmacro

'''
for name, N, signed, nc, sm, nde, ne in G:
    B += '    KIND%d %s, %s, %d, 0x%08X, %d\n' % (N, name, 'idiv' if signed else 'div', nc, sm, nde)
B += '''
    cmp byte [bad], 0
    mov al, 0x01
    je status
    mov al, 0xF1
status:
    out STATUS_PORT, al
    hlt

on_de:                                  ; interrupt 0: on with the place that the case named
    add sp, 6
    jmp [cs:back]

back: dw 0
bad:  db 0
align 4
''' + '\n'.join(out) + '\n'
open(sys.argv[1], 'w', newline='\n').write(B)
