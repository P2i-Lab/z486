; p2i_fmvid.asm (P2i Lab, 2026-12-24): REP MOVS from the memory to the video memory under the Fast core's short loop (fmvid: z486.sv "REP MOVS in
; two clocks a double word"; the queue of posted video writes in bus_unit.sv). p2i_fmv's method and most of its parts: every copy is made twice, by
; REP MOVS (the source in window A, linear 90000h, the destination in linear B0000h) and element by element with plain moves (from 94000h to
; D0000h), and both windows, ECX, ESI, EDI, DF and the faults are compared. Protected mode, paging on, CPL 0, CR0.WP set. The sources' frames are 50h
; to 57h, 5Eh, 5Fh; the destinations' are A0h to ADh (video memory; the bench keeps it at 20000h-2FFFFh: +mem_wrap_writes).
;   01 bytes, words and double words, each place of either side in its double word, 0 to 40 elements
;   02 other places and distances
;   03 the end of a page under the destination, under the source, under both, 0 to 11 double words after the start
;   04 #PF there: the destination absent, read-only; the source absent; and a destination page not dirty (no fault)
;   05 #GP there: the limit of ES, of DS; and an expand-down segment (no fault)
;   06 the destination through other pages
;   07 16-bit addresses: the end of 64 KB under either side; the registers' high halves stay
;   08 from video memory into memory, from memory into memory, and the step from video memory into memory in the middle of a copy
;   09 downwards
;   10 video writes just before the copy, a video read, an OUT and a copy back just behind it
;   11 INTR in the copy: the frames inside it hold an element's boundary, and the copy goes on
;   12 the trap flag
; Port E4: one word a part, then the fail mask (bit n: part n wrong). Status port E0: 01 when every part is right, FFh otherwise. Port 80h: the
; clocks of four copies of 1024 bytes (not compared). +p2i_fmvid_off, +p2i_vwpass_off, +p2i_vgapost_off and +p2i_fmv_off must give the same words.
BITS 32
ORG 0

STATUS_PORT    equ 0xE0
DATA_PORT      equ 0xE4
TIME_PORT      equ 0x80
CYCLE_PORT     equ 0xFC
SIGNAL_PORT    equ 0xE8
SIG_CYC_PORT   equ 0xEC
SIG_INSTR_PORT equ 0xF0
SIG_VEC_PORT   equ 0xF4
CODE_BASE      equ 0x00010000
PT_BASE        equ 0x00001000
WA             equ 0x00090000
WB             equ 0x00094000
WDA            equ 0x000B0000          ; the destination's windows
WDB            equ 0x000D0000
VAR            equ 0x00030000
V_FAIL  equ VAR + 0x00
V_PART  equ VAR + 0x04
V_HASH  equ VAR + 0x08
V_SZ    equ VAR + 0x0C                 ; 0 bytes, 1 words, 2 double words
V_N     equ VAR + 0x10                 ; elements
V_S     equ VAR + 0x14                 ; the source's and the destination's lowest address from the window's start
V_D     equ VAR + 0x18
V_DF    equ VAR + 0x1C                 ; 0 or 400h
V_M     equ VAR + 0x20                 ; elements before the fault, -1: no fault
V_XVEC  equ VAR + 0x24                 ; its vector, error code, CR2
V_XERR  equ VAR + 0x28
V_XCR2  equ VAR + 0x2C
V_FN    equ VAR + 0x30                 ; what the handlers saw: faults, vector, error code, CR2, ECX, ESI, EDI, EIP
V_FV    equ VAR + 0x34
V_FE    equ VAR + 0x38
V_FC    equ VAR + 0x3C
V_FCX   equ VAR + 0x40
V_FSI   equ VAR + 0x44
V_FDI   equ VAR + 0x48
V_FIP   equ VAR + 0x4C
V_RND   equ VAR + 0x50
V_A16   equ VAR + 0x54                 ; 1: 16-bit addresses
V_DS    equ VAR + 0x58                 ; the selectors of the copy
V_ES    equ VAR + 0x5C
V_CNT   equ VAR + 0x60
V_I     equ VAR + 0x64
V_J     equ VAR + 0x68
V_K     equ VAR + 0x6C
V_MID   equ VAR + 0x70                 ; part 11
V_ARM   equ VAR + 0x74
V_CX0   equ VAR + 0x78
V_SI0   equ VAR + 0x7C
V_DI0   equ VAR + 0x80
V_VIOL  equ VAR + 0x84
V_IP    equ VAR + 0x88                 ; the copy's instruction
V_TRAP  equ VAR + 0x8C
V_T0    equ VAR + 0x90

align 8
gdt:
    dq 0
    dq 0x00cf9b010000ffff               ; 08: code, base 10000h, 4 GB, 32-bit
    dq 0x00cf93000000ffff               ; 10: data, base 0, 4 GB
    dq 0x00499300000017ff               ; 18: data, base 0, limit 917FFh (bytes)
    dq 0x00499700000011ff               ; 20: data, base 0, expand-down: from 91200h up
    dq 0x004093090000ffff               ; 28: data, base 90000h, limit FFFFh
    dq 0x004b9300000017ff               ; 30: data, base 0, limit B17FFh (bytes)
    dq 0x004b9700000011ff               ; 38: data, base 0, expand-down: from B1200h up
    dq 0x0040930b0000ffff               ; 40: data, base B0000h, limit FFFFh
gdt_end:
gdt_desc:
    dw gdt_end - gdt - 1
    dd CODE_BASE + gdt

align 8
idt:
    dq 0
    dw db_handler, 0x0008, 0x8E00, 0    ; 01: #DB
    times 11 dq 0
    dw gp_handler, 0x0008, 0x8E00, 0    ; 0D: #GP
    dw pf_handler, 0x0008, 0x8E00, 0    ; 0E: #PF
    times (0x20 - 15) dq 0
    dw irq_handler, 0x0008, 0x8E00, 0   ; 20: the bench's INTR
idt_end:
idt_desc:
    dw idt_end - idt - 1
    dd CODE_BASE + idt

%macro SETPTE 2                         ; page %1's entry <- %2
    mov dword [ss:PT_BASE + (%1) * 4], %2
    invlpg [ss:(%1) << 12]
%endmacro
%macro PART 1
    mov dword [ss:V_PART], %1
    mov dword [ss:V_HASH], %1
    mov dword [ss:V_DF], 0
    mov dword [ss:V_M], -1
    mov dword [ss:V_A16], 0
    mov dword [ss:V_DS], 0x10
    mov dword [ss:V_ES], 0x10
%endmacro
%macro PARTEND 0
    mov eax, [ss:V_HASH]
    out DATA_PORT, eax
%endmacro
%macro FOR 2                            ; a loop over a variable: FOR var, first
    mov dword [ss:%1], %2
%endmacro
%macro NEXT 3                           ; NEXT var, last, label
    inc dword [ss:%1]
    cmp dword [ss:%1], %2
    jbe near %3
%endmacro

times 0x200 - ($ - $$) db 0x90
start:
    cli
    cld
    lgdt [cs:gdt_desc]
    lidt [cs:idt_desc]
    mov esp, 0x38000
    mov dword [ss:V_FAIL], 0
    mov dword [ss:V_RND], 0x31415926
    mov dword [ss:V_ARM], 0
    mov dword [ss:V_CNT], 0
    mov al, 0x20
    out SIG_VEC_PORT, al
    xor eax, eax
    out SIG_INSTR_PORT, ax
    xor ebx, ebx                        ; the pages
P0: movzx eax, byte [cs:maps + ebx * 2]
    movzx edx, byte [cs:maps + ebx * 2 + 1]
    shl edx, 12
    or edx, 0x63
    mov [ss:PT_BASE + eax * 4], edx
    inc ebx
    cmp ebx, (maps_end - maps) / 2
    jb P0
    mov eax, cr3
    mov cr3, eax
    mov edi, WA                         ; both windows alike
    mov ecx, 0x1000
    mov eax, 0x0BADBEEF
P1: mov [ss:edi], eax
    mov [ss:edi + WB - WA], eax
    add eax, 0x9E3779B9
    rol eax, 5
    add edi, 4
    dec ecx
    jnz P1
    mov edi, WA + 0xF000                ; the last page of the 64 KB, and the VGA page
    mov ecx, 0x800
P2: mov [ss:edi], eax
    mov [ss:edi + WB - WA], eax
    add eax, 0x9E3779B9
    rol eax, 5
    add edi, 4
    dec ecx
    jnz P2

    mov ebx, 0                          ; the destination's pages, alike too
P3: movzx edi, byte [cs:t_dpg + ebx]
    shl edi, 12
    mov ecx, 0x400
P4: mov [ss:edi], eax
    mov [ss:edi + WDB - WDA], eax
    add eax, 0x9E3779B9
    rol eax, 5
    add edi, 4
    dec ecx
    jnz P4
    inc ebx
    cmp ebx, 8
    jb P3

; ---- 01 ----
    PART 1
    FOR V_SZ, 0
A1: FOR V_I, 0                          ; the source's place
A2: FOR V_J, 0                          ; the destination's
A3: FOR V_K, 0
A4: mov ebx, [ss:V_K]
    mov ecx, [ss:V_I]
    cmp ecx, [ss:V_J]
    jne A5
    movzx eax, byte [cs:t_eq + ebx]
    jmp short A6
A5: movzx eax, byte [cs:t_ne + ebx]
A6: cmp eax, 0xFF
    je A7
    mov [ss:V_N], eax
    call vary                           ; EDX: 0, 4, ... 3Ch, another one for each copy
    lea eax, [edx + ecx + 0x100]
    mov [ss:V_S], eax
    call vary
    add edx, [ss:V_J]
    lea eax, [edx + 0x900]
    mov [ss:V_D], eax
    call copy
    inc dword [ss:V_K]
    jmp A4
A7: NEXT V_J, 3, A3
    NEXT V_I, 3, A2
    NEXT V_SZ, 2, A1
    PARTEND

; ---- 02 ----
    PART 2
    FOR V_SZ, 0
B1: FOR V_I, 0
B2: FOR V_K, 0
B3: mov ebx, [ss:V_K]
    movzx eax, byte [cs:t_ov + ebx]
    cmp eax, 0xFF
    je B4
    mov [ss:V_N], eax
    call vary
    lea eax, [edx + 0x1400]
    mov [ss:V_S], eax
    mov ebx, [ss:V_I]
    movsx edx, word [cs:t_dist + ebx * 2]
    add eax, edx
    mov [ss:V_D], eax
    call copy
    inc dword [ss:V_K]
    jmp B3
B4: NEXT V_I, (t_dist_end - t_dist) / 2 - 1, B2
    NEXT V_SZ, 2, B1
    PARTEND

; ---- 03 ----
    PART 3
    FOR V_SZ, 0
C1: FOR V_I, 0
C2: FOR V_J, 0                          ; the destination, the source, both
C3: call ends
    cmp dword [ss:V_J], 1
    je C4
    mov [ss:V_D], ebx                   ; EBX = 1000h less the double words
    mov dword [ss:V_S], 0x2200
    jb C6
    lea ebx, [ebx + 0x1000]             ; both: the source ends a page earlier or later
    mov eax, [ss:V_I]
    and eax, 3
    lea ebx, [ebx + eax * 4]
    mov [ss:V_S], ebx
    jmp short C6
C4: mov [ss:V_S], ebx
    mov dword [ss:V_D], 0x2400
C6: call copy
    NEXT V_J, 2, C3
    NEXT V_I, 11, C2
    NEXT V_SZ, 2, C1
    PARTEND

; ---- 04: page 91h or B1h (window A only) ----
    PART 4
    FOR V_SZ, 0
D1: FOR V_I, 0
D2: FOR V_J, 0                          ; the destination absent, read-only, the source absent, the destination not dirty
D3: call ends
    mov ecx, [ss:V_SZ]
    mov eax, [ss:V_I]
    shl eax, 2
    shr eax, cl
    mov [ss:V_M], eax
    mov dword [ss:V_XVEC], 14
    mov dword [ss:V_XCR2], WDA + 0x1000
    mov [ss:V_D], ebx
    mov dword [ss:V_S], 0x2200
    mov eax, [ss:V_J]
    mov edx, [cs:t_pf + eax * 8]
    cmp eax, 2
    je D7
    mov [ss:PT_BASE + 0xB1 * 4], edx
    jmp short D8
D7: mov [ss:PT_BASE + 0x91 * 4], edx
    mov dword [ss:V_XCR2], WA + 0x1000
D8:
    mov edx, [cs:t_pf + eax * 8 + 4]
    mov [ss:V_XERR], edx
    cmp eax, 2
    jb D5
    ja D4
    mov [ss:V_S], ebx
    mov dword [ss:V_D], 0x2400
    jmp short D5
D4: mov dword [ss:V_M], -1
D5: call copy_inv
    cmp dword [ss:V_J], 3
    jne D6
    mov eax, [ss:PT_BASE + 0xB1 * 4]    ; the entry is dirty now
    and eax, 0xFFF
    cmp eax, 0x63
    je D6
    call failcase
D6: NEXT V_J, 3, D3
    NEXT V_I, 9, D2
    NEXT V_SZ, 2, D1
    SETPTE 0x91, 0x00052063
    SETPTE 0xB1, 0x000A2063
    PARTEND

; ---- 05: ES or DS ends at 917FFh; an expand-down segment begins at 91200h ----
    PART 5
    FOR V_SZ, 0
E1: FOR V_I, 0
E2: FOR V_J, 0
E3: call ends
    add ebx, 0x800
    mov ecx, [ss:V_SZ]
    mov eax, [ss:V_I]
    shl eax, 2
    shr eax, cl
    mov [ss:V_M], eax
    mov dword [ss:V_XVEC], 13
    mov dword [ss:V_XERR], 0
    mov dword [ss:V_DS], 0x10
    mov dword [ss:V_ES], 0x10
    cmp dword [ss:V_J], 1
    ja E5
    je E4
    mov dword [ss:V_ES], 0x30
    mov [ss:V_D], ebx
    mov dword [ss:V_S], 0x2200
    jmp short E6
E4: mov dword [ss:V_DS], 0x18
    mov [ss:V_S], ebx
    mov dword [ss:V_D], 0x2400
    jmp short E6
E5: mov dword [ss:V_ES], 0x38
    mov dword [ss:V_M], -1
    mov dword [ss:V_D], 0x1200
    mov dword [ss:V_S], 0x2200
E6: call copy
    NEXT V_J, 2, E3
    NEXT V_I, 9, E2
    NEXT V_SZ, 2, E1
    PARTEND

; ---- 06: the destination through 98h (A) or 9Ch (B), the same frames ----
    PART 6
    FOR V_SZ, 0
F1: FOR V_I, 0
F2: FOR V_K, 0
F3: mov ebx, [ss:V_K]
    movzx eax, byte [cs:t_ov + ebx]
    cmp eax, 0xFF
    je F4
    mov [ss:V_N], eax
    call vary
    lea eax, [edx + 0x300]
    mov [ss:V_S], eax
    mov ebx, [ss:V_I]
    lea eax, [eax + ebx * 4 + 0x8000 - 8]
    mov [ss:V_D], eax
    call copy
    inc dword [ss:V_K]
    jmp F3
F4: NEXT V_I, 5, F2
    NEXT V_SZ, 2, F1
    PARTEND

; ---- 07: 16-bit addresses ----
    PART 7
    mov dword [ss:V_A16], 1
    mov dword [ss:V_DS], 0x28
    mov dword [ss:V_ES], 0x40
    FOR V_SZ, 0
G1: FOR V_I, 0
G2: FOR V_J, 0
G3: call ends
    add ebx, 0xF000
    mov [ss:V_D], ebx
    mov dword [ss:V_S], 0x800
    cmp dword [ss:V_J], 0
    je G4
    mov [ss:V_S], ebx
    mov dword [ss:V_D], 0xA00
G4: call copy
    NEXT V_J, 1, G3
    NEXT V_I, 7, G2
    NEXT V_SZ, 2, G1
    PARTEND

; ---- 08: VGA memory behind the 64 KB ----
    PART 8
    FOR V_SZ, 0
H1: FOR V_I, 0
H2: FOR V_J, 0
H3: call ends
    mov dword [ss:V_S], 0x900
    mov dword [ss:V_D], 0xA00
    mov eax, [ss:V_I]
    lea eax, [eax * 4 + 0x10040]
    cmp dword [ss:V_J], 1
    jb H4
    je H5
    cmp dword [ss:V_J], 3
    jb H6
    add ebx, 0xF000                     ; the step from memory into it
    mov [ss:V_D], ebx
    jmp short H7
H6: mov [ss:V_S], eax                   ; inside it
    add eax, 0x80
H5: mov [ss:V_D], eax                   ; into it
    jmp short H7
H4: mov [ss:V_S], eax                   ; from it
H7: call copy
    NEXT V_J, 3, H3
    NEXT V_I, 5, H2
    NEXT V_SZ, 2, H1
    PARTEND

; ---- 09: downwards ----
    PART 9
    mov dword [ss:V_DF], 0x400
    FOR V_SZ, 0
J1: FOR V_I, 0
J2: FOR V_K, 0
J3: mov ebx, [ss:V_K]
    movzx eax, byte [cs:t_ov + ebx]
    cmp eax, 0xFF
    je J4
    mov [ss:V_N], eax
    call vary
    mov eax, [ss:V_I]
    add eax, edx
    add eax, 0xF80
    mov [ss:V_S], eax
    mov ecx, [ss:V_K]
    lea eax, [eax + ecx * 4 - 4]
    mov [ss:V_D], eax
    call copy
    inc dword [ss:V_K]
    jmp J3
J4: NEXT V_I, 3, J2
    NEXT V_SZ, 2, J1
    PARTEND

; ---- 10: what stands around a copy ----
    PART 10
    FOR V_I, 0                          ; 3 to 34 double words
KK1: mov eax, [ss:V_I]
    lea ecx, [eax + 3]
    mov [ss:V_N], ecx
    mov dword [ss:V_SZ], 2
    call vary
    lea esi, [edx + WA + 0x3000]
    call vary
    lea edi, [edx + WDA + 0x3100]
    mov eax, [ss:V_RND]                 ; new bytes; the first line in the cache every second time
    xor ebx, ebx
KK2: mov [ss:esi + ebx * 4], eax
    add eax, 0x9E3779B9
    rol eax, 5
    inc ebx
    cmp ebx, ecx
    jb KK2
    mov [ss:V_RND], eax
    test dword [ss:V_I], 1
    jz KK3
    add eax, [ss:esi]
KK3: mov ebp, [ss:esi + ebx * 4 - 4]     ; the last one, for the read behind the copy
    push esi
    push edi
    mov [es:edi - 4], ebx               ; three writes in the queue
    mov [es:edi - 8], ebp
    mov [es:edi - 12], cx
    rep movsd
    mov eax, [es:edi - 4]               ; read back at once
    cmp eax, ebp
    jne KK7
    mov eax, [ss:esp]
    mov edx, [es:eax - 4]               ; what the writes before the copy left
    cmp edx, ebx
    jne KK7
    mov edx, [es:eax - 8]
    cmp edx, ebp
    jne KK7
    mov esi, [ss:esp]                   ; a second copy, and an OUT and a third (video memory to memory) right behind it
    push edi
    mov edi, esi
    mov esi, [ss:esp + 8]
    mov ecx, ebx
    rep movsd
    out 0x84, al
    pop edi
    mov esi, [ss:esp]
    mov edi, WA + 0x3800
    mov ecx, ebx
    rep movsd
    mov esi, [ss:esp + 4]               ; the source against what came back
    xor ecx, ecx
KK4: mov eax, [ss:esi + ecx * 4]
    cmp eax, [ss:WA + 0x3800 + ecx * 4]
    jne KK7
    call mix
    inc ecx
    cmp ecx, ebx
    jb KK4
    jmp short KK8
KK7: call failcase
KK8: pop edi
    pop esi
    NEXT V_I, 31, KK1
    mov esi, WA + 0x3000                ; both windows alike again
    mov ecx, 0x400
KK9: mov eax, [ss:esi]
    mov [ss:esi + WB - WA], eax
    mov eax, [ss:esi + WDA - WA]
    mov [ss:esi + WDB - WA], eax
    add esi, 4
    dec ecx
    jnz KK9
    PARTEND

; ---- 11: INTR, 20 to 200 clocks after the request ----
    PART 11
    mov dword [ss:V_MID], 0
    mov dword [ss:V_VIOL], 0
    FOR V_SZ, 0
L1: FOR V_I, 0
L2: mov dword [ss:V_N], 100
    call vary
    lea eax, [edx + 0x180]
    mov [ss:V_S], eax
    call vary
    lea eax, [edx + 0xEC0]
    mov [ss:V_D], eax
    mov dword [ss:V_ARM], 1
    call copy
    mov dword [ss:V_ARM], 0
    NEXT V_I, 14, L2
    NEXT V_SZ, 2, L1
    cmp dword [ss:V_VIOL], 0
    jne L3
    cmp dword [ss:V_MID], 0
    jne L4
L3: call failcase
L4: PARTEND

; ---- 12: the trap flag ----
    PART 12
    FOR V_SZ, 0
M1: mov dword [ss:V_TRAP], 0
    mov dword [ss:V_VIOL], 0
    mov dword [ss:V_N], 9
    mov dword [ss:V_S], 0x200
    mov dword [ss:V_D], 0xFF0
    mov dword [ss:V_DF], 0x100          ; (TF: copy loads it with DF)
    call copy
    mov dword [ss:V_DF], 0
    cmp dword [ss:V_VIOL], 0
    jne M2
    cmp dword [ss:V_TRAP], 2            ; the JMP's before the copy, and one behind it at least
    jae M3
M2: call failcase
M3: NEXT V_SZ, 2, M1
    PARTEND

; ---- the clocks of 1024 bytes by double words, words, bytes, and by double words of which the source is in no cache ----
    PART 13
    xor ebx, ebx
N1: mov esi, WA + 0x100
    mov edi, WDA + 0x2100
    mov ecx, 256
    rep movsd                           ; into the caches
    mov esi, WA + 0x100
    mov edi, WDA + 0x2100
    cmp ebx, 3
    jne N3
    mov esi, 0x68100                    ; lines that nobody has read yet
N3:
    in eax, CYCLE_PORT
    mov edx, eax
    cmp ebx, 1
    je N4
    cmp ebx, 2
    je N5
    mov ecx, 256
    rep movsd
    jmp short N6
N4: mov ecx, 512
    rep movsw
    jmp short N6
N5: mov ecx, 1024
    rep movsb
N6: in eax, CYCLE_PORT
    sub eax, edx
    out TIME_PORT, eax
    inc ebx
    cmp ebx, 4
    jb N1

    mov eax, [ss:V_FAIL]
    out DATA_PORT, eax
    test eax, eax
    jnz Z1
    mov al, 0x01
    out STATUS_PORT, al
    hlt
Z1: mov al, 0xFF
    out STATUS_PORT, al
    hlt

; V_N <- V_I double words of elements and six more; EBX <- 1000h less V_I double words
ends:
    mov ecx, [ss:V_SZ]
    mov eax, [ss:V_I]
    mov ebx, eax
    neg ebx
    lea ebx, [ebx * 4 + 0x1000]
    lea eax, [eax * 4 + 24]
    shr eax, cl
    mov [ss:V_N], eax
    ret

; EDX <- 0, 4, ... 3Ch, in a disorder
vary:
    inc dword [ss:V_CNT]
    mov edx, [ss:V_CNT]
    imul edx, edx, 20
    shr edx, 1
    and edx, 0x3C
    ret

; one copy (V_SZ, V_N, V_S, V_D, V_DF, V_DS, V_ES, V_A16, V_M, ...) in both windows
copy_inv:
    invlpg [ss:WA + 0x1000]
    invlpg [ss:WDA + 0x1000]
copy:
    pushad
    mov ecx, [ss:V_SZ]                  ; new bytes in the source
    mov ebx, [ss:V_N]
    shl ebx, cl
    shr ebx, 2
    add ebx, 2
    mov edi, [ss:V_S]
    and edi, ~3
    mov ecx, [ss:PT_BASE + 0x91 * 4]    ; (through a whole entry: the page may be absent or read-only here)
    mov dword [ss:PT_BASE + 0x91 * 4], 0x00052063
    invlpg [ss:WA + 0x1000]
    mov eax, [ss:V_RND]
R1: mov [ss:edi + WA], eax
    mov [ss:edi + WB], eax
    add eax, 0x9E3779B9
    rol eax, 5
    add edi, 4
    cmp dword [ss:V_A16], 0
    je R2
    and edi, 0xFFFF
R2: dec ebx
    jnz R1
    mov [ss:V_RND], eax
    mov [ss:PT_BASE + 0x91 * 4], ecx
    invlpg [ss:WA + 0x1000]
    mov dword [ss:V_FN], 0
; REP MOVS
    mov ecx, [ss:V_N]
    mov esi, [ss:V_S]
    mov edi, [ss:V_D]
    test dword [ss:V_DF], 0x400
    jz R3
    mov eax, ecx                        ; downwards: from the last element
    dec eax
    js R3
    mov ebx, ecx
    mov ecx, [ss:V_SZ]
    shl eax, cl
    mov ecx, ebx
    add esi, eax
    add edi, eax
R3: cmp dword [ss:V_A16], 0
    jne R4
    add esi, WA
    add edi, WDA
    jmp short R5
R4: or ecx, 0x5A5A0000
    or esi, 0x7B7B0000
    or edi, 0x1C1C0000
R5: mov [ss:V_CX0], ecx
    mov [ss:V_SI0], esi
    mov [ss:V_DI0], edi
    mov ds, [ss:V_DS]
    mov es, [ss:V_ES]
    cmp dword [ss:V_ARM], 0
    je R6
    mov eax, [ss:V_I]
    imul eax, eax, 13
    add eax, 20
    out SIG_CYC_PORT, ax
    sti
    mov al, 1
    out SIGNAL_PORT, al
R6: mov edx, [ss:V_SZ]
    mov eax, [ss:V_A16]
    lea edx, [edx + eax * 4]
    mov eax, [cs:t_ins + edx * 4]
    mov [ss:V_IP], eax
    mov edx, eax
    push dword [ss:V_DF]
    test dword [ss:V_ARM], 1
    jz R7
    or dword [ss:esp], 0x200
R7: popfd
    jmp edx
i_b: rep movsb
    jmp short i_x
i_w: rep movsw
    jmp short i_x
i_d: rep movsd
    jmp short i_x
i16b: a16 rep movsb
    jmp short i_x
i16w: a16 rep movsw
    jmp short i_x
i16d: a16 rep movsd
i_x:
    mov dword [ss:V_IP], 0
    pushfd
    nop
    nop
    push dword 2
    popfd
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    pop edx                             ; DF as before
    xor edx, [ss:V_DF]
    test edx, 0x400
    jz S1
    call failcase
S1: mov eax, ecx                        ; ECX = 0 (CX in 16-bit addresses), ESI and EDI behind the last element
    call mix
    mov ebx, [ss:V_CX0]
    call after
    cmp ebx, 0
    je S2
    call failcase
S2: mov eax, [ss:V_FN]                  ; the faults
    call mix
    cmp dword [ss:V_M], -1
    je S4
    cmp eax, 1
    jne S3
    mov eax, [ss:V_FV]
    call mix
    cmp eax, [ss:V_XVEC]
    jne S3
    mov eax, [ss:V_FE]
    call mix
    cmp eax, [ss:V_XERR]
    jne S3
    cmp dword [ss:V_XVEC], 14
    jne S5
    mov eax, [ss:V_FC]
    call mix
    cmp eax, [ss:V_XCR2]
    jne S3
S5: mov eax, [ss:V_N]                   ; the elements left at the fault
    sub eax, [ss:V_M]
    cmp eax, [ss:V_FCX]
    jne S3
    mov ecx, [ss:V_FCX]
    mov esi, [ss:V_FSI]
    mov edi, [ss:V_FDI]
    mov ebx, [ss:V_M]
    call after
    cmp ebx, 0
    je T0
S3: call failcase
    jmp short T0
S4: cmp eax, 0
    jne S3
; the model
T0: mov ecx, [ss:V_N]
    mov esi, [ss:V_S]
    mov edi, [ss:V_D]
    mov edx, 1
    push ecx
    mov ecx, [ss:V_SZ]
    shl edx, cl
    pop ecx
    test dword [ss:V_DF], 0x400
    jz T1
    mov eax, ecx
    dec eax
    js T1
    imul eax, edx
    add esi, eax
    add edi, eax
    neg edx
T1: cmp dword [ss:V_A16], 0
    jne T6
    cmp dword [ss:V_SZ], 1
    jb T11
    je T12
T10: dec ecx                            ; (tight loops for 32-bit addresses)
    js T9
    mov eax, [ss:esi + WB]
    mov [ss:edi + WDB], eax
    add esi, edx
    add edi, edx
    jmp short T10
T11: dec ecx
    js T9
    mov al, [ss:esi + WB]
    mov [ss:edi + WDB], al
    add esi, edx
    add edi, edx
    jmp short T11
T12: dec ecx
    js T9
    mov ax, [ss:esi + WB]
    mov [ss:edi + WDB], ax
    add esi, edx
    add edi, edx
    jmp short T12
T6: test ecx, ecx
    jz T9
    and esi, 0xFFFF
    and edi, 0xFFFF
    cmp dword [ss:V_SZ], 1
    jb T3
    je T4
    mov eax, [ss:esi + WB]
    mov [ss:edi + WDB], eax
    jmp short T5
T3: mov al, [ss:esi + WB]
    mov [ss:edi + WDB], al
    jmp short T5
T4: mov ax, [ss:esi + WB]
    mov [ss:edi + WDB], ax
T5: add esi, edx
    add edi, edx
    dec ecx
    jmp short T6
T9: mov esi, [ss:V_D]
    call same_d
    mov esi, [ss:V_S]
    call same
    popad
    ret

; EBX elements (16 bits of it in 16-bit addresses) must lie between V_SI0 / V_DI0 and ESI / EDI: EBX <- 0 if so. ESI and EDI mixed
after:
    mov edx, ebx
    cmp dword [ss:V_A16], 0
    je AF1
    and edx, 0xFFFF
AF1: push ecx
    mov ecx, [ss:V_SZ]
    shl edx, cl
    pop ecx
    test dword [ss:V_DF], 0x400
    jz AF2
    neg edx
AF2: mov ebx, 1
    mov eax, [ss:V_SI0]
    cmp dword [ss:V_A16], 0
    jne AF3
    add eax, edx
    cmp eax, esi
    jne AF9
    mov eax, [ss:V_DI0]
    add eax, edx
    cmp eax, edi
    jne AF9
    jmp short AF8
AF3: add ax, dx
    cmp eax, esi
    jne AF9
    mov eax, [ss:V_DI0]
    add ax, dx
    cmp eax, edi
    jne AF9
    cmp dword [ss:V_FN], 0
    jne AF8
    cmp ecx, 0x5A5A0000                 ; ECX's high half stays
    jne AF9
AF8: xor ebx, ebx
AF9: mov eax, esi
    call mix
    mov eax, edi
    call mix
    ret

; both windows must be the same from 16 bytes before ESI to 16 bytes behind V_N elements from there
same:
    and esi, ~3
    sub esi, 16
    jns SA0
    xor esi, esi
SA0: mov ebx, [ss:V_N]
    mov ecx, [ss:V_SZ]
    shl ebx, cl
    shr ebx, 2
    add ebx, 9
    cmp dword [ss:V_A16], 0
    jne SA1
SA4: mov eax, [ss:esi + WA]
    cmp eax, [ss:esi + WB]
    jne SA3
    add esi, 4
    dec ebx
    jnz SA4
    ret
SA1: mov eax, [ss:esi + WA]
    cmp eax, [ss:esi + WB]
    jne SA3
    add esi, 4
    and esi, 0xFFFF
    dec ebx
    jnz SA1
    ret
SA3: call failcase
    ret

same_d:
    and esi, ~3
    sub esi, 16
    jns SD0
    xor esi, esi
SD0: mov ebx, [ss:V_N]
    mov ecx, [ss:V_SZ]
    shl ebx, cl
    shr ebx, 2
    add ebx, 9
    cmp dword [ss:V_A16], 0
    jne SD1
SD4: mov eax, [ss:esi + WDA]
    cmp eax, [ss:esi + WDB]
    jne SD3
    add esi, 4
    dec ebx
    jnz SD4
    ret
SD1: mov eax, [ss:esi + WDA]
    cmp eax, [ss:esi + WDB]
    jne SD3
    add esi, 4
    and esi, 0xFFFF
    dec ebx
    jnz SD1
    ret
SD3: call failcase
    ret

; V_HASH <- rol(V_HASH, 7) xor EAX
mix:
    pushfd
    rol dword [ss:V_HASH], 7
    xor [ss:V_HASH], eax
    popfd
    ret

; V_FAIL |= 1 << part; the first wrong copy to port 80h (EEEE0000h + part, size, elements, source, destination)
failcase:
    pushfd
    pushad
    mov ecx, [ss:V_PART]
    mov eax, 1
    shl eax, cl
    test [ss:V_FAIL], eax
    jnz FC1
    or [ss:V_FAIL], eax
    lea eax, [ecx + 0xEEEE0000]
    out TIME_PORT, eax
    mov eax, [ss:V_SZ]
    out TIME_PORT, eax
    mov eax, [ss:V_N]
    out TIME_PORT, eax
    mov eax, [ss:V_S]
    out TIME_PORT, eax
    mov eax, [ss:V_D]
    out TIME_PORT, eax
FC1: popad
    popfd
    ret

runaway:
    mov eax, 0x5AEEEEEE
    out DATA_PORT, eax
    mov eax, [ss:V_PART]
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

; #PF: page 91h whole again. #GP: DS and ES flat (their bases are 0 in part 5). Then the instruction again
pf_handler:
    mov dword [ss:V_FV], 14
    push eax
    mov eax, cr2
    mov [ss:V_FC], eax
    mov dword [ss:PT_BASE + 0x91 * 4], 0x00052063
    mov dword [ss:PT_BASE + 0xB1 * 4], 0x000A2063
    invlpg [ss:eax]
    jmp short HF
gp_handler:
    mov dword [ss:V_FV], 13
    push eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
HF: mov eax, [ss:esp + 4]
    mov [ss:V_FE], eax
    mov eax, [ss:esp + 8]
    mov [ss:V_FIP], eax
    cmp eax, [ss:V_IP]                  ; only the copies may fault
    jne runaway
    mov [ss:V_FCX], ecx
    mov [ss:V_FSI], esi
    mov [ss:V_FDI], edi
    inc dword [ss:V_FN]
    cmp dword [ss:V_FN], 4
    ja runaway
    pop eax
    add esp, 4
    iretd

; INTR: inside the copy, ESI and EDI have moved by the elements taken off ECX
irq_handler:
    push eax
    push edx
    push ecx
    mov eax, [ss:esp + 12]
    cmp eax, [ss:V_IP]
    jne IR2
    inc dword [ss:V_MID]
    mov eax, [ss:V_CX0]
    sub eax, ecx
    mov ecx, [ss:V_SZ]
    shl eax, cl
    mov edx, esi
    sub edx, [ss:V_SI0]
    cmp eax, edx
    jne IR1
    mov edx, edi
    sub edx, [ss:V_DI0]
    cmp eax, edx
    je IR2
IR1: inc dword [ss:V_VIOL]
IR2: pop ecx
    pop edx
    pop eax
    iretd

; #DB: the same at the copy and behind it
db_handler:
    push eax
    push edx
    push ecx
    mov eax, [ss:esp + 12]
    cmp eax, [ss:V_IP]
    je DB1
    cmp dword [ss:V_IP], 0
    je DB3                              ; behind the copy
    sub eax, 2                          ; behind it: 2 bytes, 3 with the prefix of the words
    cmp dword [ss:V_SZ], 1
    jne DB0
    dec eax
DB0: cmp eax, [ss:V_IP]
    jne DB3
DB1: mov eax, [ss:V_CX0]
    sub eax, ecx
    mov ecx, [ss:V_SZ]
    shl eax, cl
    mov edx, esi
    sub edx, [ss:V_SI0]
    cmp eax, edx
    jne DB4
    mov edx, edi
    sub edx, [ss:V_DI0]
    cmp eax, edx
    je DB2
DB4: inc dword [ss:V_VIOL]
DB2: inc dword [ss:V_TRAP]
DB3: pop ecx
    pop edx
    pop eax
    iretd

align 4
t_ins dd i_b, i_w, i_d, 0, i16b, i16w, i16d
t_pf dd 0x000A2062, 2, 0x000A2061, 3, 0x00052062, 0, 0x000A2023, 0
t_dpg db 0xB0, 0xB1, 0xB2, 0xB3, 0xB8, 0xB9, 0xBF, 0xC0
t_dist dw -16, -12, -8, -4, -3, -2, -1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 12, 16, 20, 28, 4092, 4096, 4100, -4092, -4096, -4100
t_dist_end:
t_eq db 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 16, 18, 23, 31, 40, 0xFF
t_ne db 5, 14, 0xFF
t_ov db 5, 12, 21, 0xFF
maps db 0x90, 0x50, 0x91, 0x52, 0x92, 0x54, 0x93, 0x56, 0x94, 0x51, 0x95, 0x53, 0x96, 0x55, 0x97, 0x57
    db 0x9F, 0x5E, 0xA3, 0x5F, 0xA0, 0xAE, 0xA4, 0xAF
    db 0xB0, 0xA0, 0xB1, 0xA2, 0xB2, 0xA4, 0xB3, 0xA6, 0xD0, 0xA1, 0xD1, 0xA3, 0xD2, 0xA5, 0xD3, 0xA7
    db 0xB8, 0xA8, 0xB9, 0xAA, 0xD8, 0xA9, 0xD9, 0xAB, 0xBF, 0xAC, 0xDF, 0xAD, 0xC0, 0x58, 0xE0, 0x59
maps_end:

times 0x4000 - ($ - $$) db 0
