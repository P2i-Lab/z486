; p2i_walkt.asm (P2i Lab): the time of a page walk.
;
; 320 linear pages (more than the TLB's 32 entries and its 256-entry side table hold) mapped on 32
; frames, one dword read or written in each, every time at another cache line: once the lines and
; the page entries are in the cache, each access costs a page walk and a cache hit.
; Port 80h (clocks, not compared), per measure: the number (1-6), the clocks of the second of two
; passes over the pages.
;   1  320 loads, every access a walk        2  the same loads within one page (no walk)
;   3  320 stores, every access a walk       4  the same stores within one page
;   5  320 loads whose entries' Accessed bit is cleared before the pass
;   6  320 loads across two pages (two walks each)
; Port E4: the sum of the loaded dwords; status port E0: 01.

BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CYCLE_PORT  equ 0xFC
TIME_PORT   equ 0x80
PD          equ 0x00000000
PT1         equ 0x00002000
L1          equ 0x00400000
FR          equ 0x00020000              ; frames 20000-3FFFF
N           equ 320
CODEB       equ 0x00010000

start:
    mov esp, 0x0004F000
    cld
    mov dword [PD + 4], PT1 + 0x27
    call tables
    mov edi, FR
    mov eax, 0x01020304
    mov ecx, 32768
.fill:
    stosd
    add eax, 0x00010001
    dec ecx
    jnz .fill
    xor ebp, ebp

    mov ebx, 1                          ; loads, a page each
    mov edx, 4096 + 16
    call loads
    mov edx, 16                         ; loads in one page (4096 bytes: 256 lines, then again)
    call loads1
    mov edx, 4096 + 16
    call stores
    mov edx, 16
    call stores1
    call tables                         ; 5: Accessed bits cleared
    mov eax, cr3
    mov cr3, eax
    mov ebx, 5
    mov edx, 4096 + 16
    call onepass
    call tables2                        ; 6: across two pages
    mov eax, cr3
    mov cr3, eax
    mov ebx, 6
    mov esi, L1 + 0xFFE
    mov edx, 4096
    call cross

    mov eax, ebp
    out DATA_PORT, eax
    mov al, 0x01
    out STATUS_PORT, al
    hlt

; N pages from PT1: frame (i mod 32), present, writable, user, Accessed clear
tables:
    mov edi, PT1
    xor ecx, ecx
.t: mov eax, ecx
    and eax, 31
    shl eax, 12
    add eax, FR + 7
    stosd
    inc ecx
    cmp ecx, N + 2
    jb .t
    ret
; the same with Accessed and Dirty set
tables2:
    call tables
    mov edi, PT1
    mov ecx, N + 2
.u: or dword [edi], 0x60
    add edi, 4
    dec ecx
    jnz .u
    ret

%macro PASS 1                           ; twice over N steps of EDX from ESI = L1; the second one timed
    mov al, 0
%%again:
    mov [CODEB + turn], al
    mov esi, L1
    mov ecx, N / 8
    in eax, CYCLE_PORT
    mov [CODEB + t0], eax
align 16
%%l:
%rep 8
    %1
    add esi, edx
%endrep
    dec ecx
    jnz %%l
    in eax, CYCLE_PORT
    sub eax, [CODEB + t0]
    mov edi, eax
    mov al, [CODEB + turn]
    inc al
    cmp al, 2
    jb near %%again
    mov eax, ebx
    out TIME_PORT, eax
    mov eax, edi
    out TIME_PORT, eax
    inc ebx
    ret
%endmacro

loads:
    PASS {add ebp, [esi]}
loads1:
    PASS {add ebp, [esi]}
stores:
    PASS {mov [esi], ebp}
stores1:
    PASS {mov [esi], ebp}

onepass:
    mov esi, L1
    mov ecx, N / 8
    in eax, CYCLE_PORT
    mov [CODEB + t0], eax
align 16
.l:
%rep 8
    add ebp, [esi]
    add esi, edx
%endrep
    dec ecx
    jnz .l
    in eax, CYCLE_PORT
    sub eax, [CODEB + t0]
    mov edi, eax
    mov eax, ebx
    out TIME_PORT, eax
    mov eax, edi
    out TIME_PORT, eax
    ret

cross:
    mov al, 0
.again:
    mov [CODEB + turn], al
    mov esi, L1 + 0xFFE
    mov ecx, N / 8
    in eax, CYCLE_PORT
    mov [CODEB + t0], eax
align 16
.l:
%rep 8
    add ebp, [esi]
    add esi, edx
%endrep
    dec ecx
    jnz .l
    in eax, CYCLE_PORT
    sub eax, [CODEB + t0]
    mov edi, eax
    mov al, [CODEB + turn]
    inc al
    cmp al, 2
    jb near .again
    mov eax, ebx
    out TIME_PORT, eax
    mov eax, edi
    out TIME_PORT, eax
    ret

align 4
t0   dd 0
turn dd 0
