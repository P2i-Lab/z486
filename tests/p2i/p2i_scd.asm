; p2i_scd.asm (P2i Lab, 2026-12-16): REP SCAS under the Fast core's short loop (scd: z486.sv "REP SCAS by double words", microcode
; words B58-B5A). Every scan is made twice, by REPNE or REPE SCAS and element by element with CMP (the model); ECX, EDI, the six
; arithmetic flags and, for a fault, the elements done before it, CR2 and its error code must be the same. The elements that go on
; or end the scan differ from the accumulator by one bit, the ones behind the end are of both kinds, the ones before the start end
; it. Protected mode, paging on (cr3 = 0, the page table of linear 0-3FFFFFh at 1000h), CPL 0. The window is linear 90000h
; (frames 50h, 52h, 54h); 9Fh -> 56h, and behind it lies a page of VGA memory (A0h -> A0000h).
;   1 bytes, words and double words, REPNE and REPE, at each place in a double word, the end at each element from the first one
;     on, the count ending at the element before it, at it, one behind it, far behind it
;   2 the end of a page, 0 to 9 double words after the start, the scan's end around it; the next page lies in another frame
;   3 the same, the next page absent: one #PF if the scan gets there, none if it ends before
;   4 the same at the limit of ES: #GP
;   5 16-bit addresses: the registers' high halves stay, the offset goes on from FFFFh to 0
;   6 downwards
;   7 ES's base at 1, 2 and 3 bytes from a double word
;   8 VGA memory: in it, and from memory into it
;   9 INTR in the scan: the frames inside it hold an element's boundary, and the scan goes on
;  10 the trap flag: the same registers (how many traps come inside the scan is not judged)
;  11 scans of 60 to 190 elements across a page's end
; Port E4: one word a part (a hash of the registers, the flags and the faults; nothing that depends on the clocks), then the fail
; mask (bit n: part n wrong). Status port E0: 01 when every part is right, FFh otherwise. Port 80h: the clocks of three scans of
; 1 KB (not compared). +p2i_scd_off must give the same words.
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
W              equ 0x00090000
VAR            equ 0x00030000
V_FAIL  equ VAR + 0x00
V_PART  equ VAR + 0x04
V_HASH  equ VAR + 0x08
V_SZ    equ VAR + 0x0C                 ; 0 bytes, 1 words, 2 double words
V_N     equ VAR + 0x10                 ; the count
V_D     equ VAR + 0x14                 ; the first element, from the window's start
V_P     equ VAR + 0x18                 ; the element that ends the scan (7FFFFFFFh: none)
V_PFX   equ VAR + 0x1C                 ; 0 REPNE, 1 REPE
V_DF    equ VAR + 0x20                 ; 0 or 400h
V_ACC   equ VAR + 0x24
V_M     equ VAR + 0x28                 ; elements before the fault, -1: no fault
V_XVEC  equ VAR + 0x2C
V_XCR2  equ VAR + 0x30
V_FN    equ VAR + 0x34                 ; what the handlers saw: faults, vector, error code, CR2, ECX, EDI
V_FV    equ VAR + 0x38
V_FE    equ VAR + 0x3C
V_FC    equ VAR + 0x40
V_FCX   equ VAR + 0x44
V_FDI   equ VAR + 0x48
V_RND   equ VAR + 0x4C
V_A16   equ VAR + 0x50
V_ES    equ VAR + 0x54
V_OFS   equ VAR + 0x58                 ; what ES's base leaves of the window's address
V_I     equ VAR + 0x5C
V_J     equ VAR + 0x60
V_K     equ VAR + 0x64
V_L     equ VAR + 0x68
V_CX0   equ VAR + 0x6C
V_DI0   equ VAR + 0x70
V_IP    equ VAR + 0x74
V_MID   equ VAR + 0x78
V_VIOL  equ VAR + 0x7C
V_ARM   equ VAR + 0x80
V_TRAP  equ VAR + 0x84
V_GCX   equ VAR + 0x88                 ; what SCAS left: ECX, EDI, flags
V_GDI   equ VAR + 0x8C
V_GFL   equ VAR + 0x90
V_FL0   equ VAR + 0x94                 ; the flags before
V_T0    equ VAR + 0x98
V_CNT   equ VAR + 0x9C
V_BITS  equ VAR + 0xA0                 ; 7, 15, 31: a bit's number
V_MASK  equ VAR + 0xA4                 ; the address size

align 8
gdt:
    dq 0
    dq 0x00cf9b010000ffff               ; 08: code, base 10000h, 4 GB, 32-bit
    dq 0x00cf93000000ffff               ; 10: data, base 0, 4 GB
    dq 0x00499300000017ff               ; 18: data, base 0, limit 917FFh (bytes)
    dq 0x004093090000ffff               ; 20: data, base 90000h, limit FFFFh
    dq 0x00cf93000001ffff               ; 28: data, base 1, 4 GB
    dq 0x00cf93000002ffff               ; 30: data, base 2
    dq 0x00cf93000003ffff               ; 38: data, base 3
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

%macro PART 1
    mov dword [V_PART], %1
    mov dword [V_HASH], %1
    mov dword [V_DF], 0
    mov dword [V_M], -1
    mov dword [V_A16], 0
    mov dword [V_OFS], W
    mov dword [V_ES], 0x10
%endmacro
%macro PARTEND 0
    mov eax, [V_HASH]
    out DATA_PORT, eax
    in eax, CYCLE_PORT
    out TIME_PORT, eax
%endmacro
%macro FOR 2
    mov dword [%1], %2
%endmacro
%macro NEXT 3                           ; NEXT var, last, label
    inc dword [%1]
    cmp dword [%1], %2
    jbe near %3
%endmacro

times 0x200 - ($ - $$) db 0x90
start:
    cli
    cld
    lgdt [cs:gdt_desc]
    lidt [cs:idt_desc]
    mov esp, 0x38000
    xor eax, eax
    mov [V_FAIL], eax
    mov [V_ARM], eax
    mov [V_CNT], eax
    mov [V_TRAP], eax
    mov dword [V_RND], 0x31415926
    mov dword [PT_BASE + 0x90 * 4], 0x00050063
    mov dword [PT_BASE + 0x91 * 4], 0x00052063
    mov dword [PT_BASE + 0x92 * 4], 0x00054063
    mov dword [PT_BASE + 0x9F * 4], 0x00056063
    mov dword [PT_BASE + 0xA0 * 4], 0x000A0063
    mov eax, cr3
    mov cr3, eax
    mov al, 0x20
    out SIG_VEC_PORT, al
    xor eax, eax
    out SIG_INSTR_PORT, ax

; ---- 1 ----
    PART 1
    FOR V_SZ, 0
A1: FOR V_PFX, 0
A2: FOR V_I, 0                          ; the place
A3: FOR V_J, 0                          ; the end
A4: FOR V_K, 0                          ; the count
A5: call newacc
    mov eax, [V_I]
    add eax, 0x100
    mov edx, [V_CNT]                    ; another double word each time
    and edx, 0x3F
    lea eax, [eax + edx * 4]
    mov [V_D], eax
    mov eax, [V_J]
    mov [V_P], eax
    mov ecx, [V_K]
    add eax, [cs:t_n + ecx * 4]
    mov [V_N], eax
    call scan
    NEXT V_K, 3, A5
    mov ecx, [V_SZ]
    mov eax, [cs:t_lastp + ecx * 4]
    inc dword [V_J]
    cmp [V_J], eax
    jbe near A4
    NEXT V_I, 3, A3
    NEXT V_PFX, 1, A2
    NEXT V_SZ, 2, A1
    PARTEND

; ---- 2, 3, 4: a page's end, an absent page, ES's limit ----
    PART 2
    mov dword [V_L], 0x1000
    call ends
    PARTEND
    PART 3
    mov dword [V_L], 0x1000
    call ends
    PARTEND
    PART 4
    mov dword [V_L], 0x1800
    call ends
    PARTEND

; ---- 5: 16-bit addresses ----
    PART 5
    mov dword [V_A16], 1
    mov dword [V_ES], 0x20
    FOR V_SZ, 0
E1: FOR V_PFX, 0
E2: FOR V_I, 0
E3: FOR V_J, 0
E4: call newacc
    mov eax, [V_I]
    neg eax
    mov ecx, [V_SZ]
    shl eax, cl
    add eax, 0x10000                    ; V_I elements before FFFFh's end
    mov [V_D], eax
    mov eax, [V_J]
    mov edx, eax
    and edx, 1
    lea eax, [eax * 4 + edx]
    mov [V_P], eax
    add eax, [V_I]
    inc eax
    mov [V_N], eax
    call scan
    NEXT V_J, 6, E4
    NEXT V_I, 17, E3
    NEXT V_PFX, 1, E2
    NEXT V_SZ, 2, E1
    PARTEND

; ---- 6: downwards ----
    PART 6
    mov dword [V_DF], 0x400
    FOR V_SZ, 0
G1: FOR V_PFX, 0
G2: FOR V_I, 0
G3: FOR V_J, 0
G4: call newacc
    mov eax, [V_I]
    add eax, 0x400
    mov [V_D], eax
    mov eax, [V_J]
    lea eax, [eax * 4 + eax]
    mov [V_P], eax
    add eax, [V_I]
    mov [V_N], eax
    call scan
    NEXT V_J, 4, G4
    NEXT V_I, 5, G3
    NEXT V_PFX, 1, G2
    NEXT V_SZ, 2, G1
    PARTEND

; ---- 7: ES's base ----
    PART 7
    FOR V_SZ, 0
H1: FOR V_PFX, 0
H2: FOR V_I, 1
H3: FOR V_J, 0
H4: call newacc
    mov eax, [V_I]
    mov edx, W
    sub edx, eax
    mov [V_OFS], edx
    lea eax, [eax * 8 + 0x20]
    mov [V_ES], eax
    mov eax, [V_J]
    and eax, 7
    add eax, 0x500
    mov [V_D], eax
    mov eax, [V_J]
    mov [V_P], eax
    add eax, 3
    mov [V_N], eax
    call scan
    NEXT V_J, 23, H4
    NEXT V_I, 3, H3
    NEXT V_PFX, 1, H2
    NEXT V_SZ, 2, H1
    PARTEND

; ---- 8: VGA memory ----
    PART 8
    FOR V_SZ, 0
I1: FOR V_PFX, 0
I2: FOR V_I, 0
I3: FOR V_J, 0
I4: call newacc
    mov eax, [V_I]
    mov eax, [cs:t_vga + eax * 4]
    mov [V_D], eax
    mov eax, [V_J]
    lea eax, [eax * 2 + eax]
    mov [V_P], eax
    add eax, 4
    mov [V_N], eax
    call scan
    NEXT V_J, 5, I4
    NEXT V_I, 3, I3
    NEXT V_PFX, 1, I2
    NEXT V_SZ, 2, I1
    PARTEND

; ---- 9: INTR ----
    PART 9
    mov dword [V_ARM], 1
    mov dword [V_MID], 0
    mov dword [V_VIOL], 0
    FOR V_SZ, 0
J1: FOR V_PFX, 0
J2: FOR V_I, 0
J3: call newacc
    mov dword [V_D], 0x700
    mov eax, [V_I]
    and eax, 3
    add [V_D], eax
    mov dword [V_P], 90
    mov dword [V_N], 100
    call scan
    NEXT V_I, 23, J3
    NEXT V_PFX, 1, J2
    NEXT V_SZ, 2, J1
    mov dword [V_ARM], 0
    cmp dword [V_VIOL], 0
    je J4
    call failcase
J4: cmp dword [V_MID], 20               ; most of them come inside a scan
    ja J5
    call failcase
J5: PARTEND

; ---- 10: the trap flag ----
    PART 10
    mov dword [V_ARM], 2
    mov dword [V_VIOL], 0
    FOR V_SZ, 0
TF1: FOR V_PFX, 0
TF2: call newacc
    mov dword [V_D], 0x900
    mov dword [V_P], 17
    mov dword [V_N], 20
    call scan
    NEXT V_PFX, 1, TF2
    NEXT V_SZ, 2, TF1
    mov dword [V_ARM], 0
    cmp dword [V_VIOL], 0
    je TF3
    call failcase
TF3: PARTEND

; ---- 11: long scans ----
    PART 11
    FOR V_SZ, 0
TL1: FOR V_PFX, 0
TL2: FOR V_I, 0
TL3: call newacc
    mov eax, [V_I]
    and eax, 1
    add eax, 0xE00
    mov [V_D], eax
    call rnd
    and eax, 0x7F
    add eax, 60
    mov [V_P], eax
    call rnd
    and eax, 0x7F
    add eax, 70
    mov [V_N], eax
    call scan
    NEXT V_I, 5, TL3
    NEXT V_PFX, 1, TL2
    NEXT V_SZ, 2, TL1
    PARTEND

; ---- the clocks: 1 KB of bytes, words, double words without an end, in the L1 ----
    xor eax, eax
    mov edi, W + 0x1000
    mov ecx, 0x110
L0: mov [edi], eax
    mov edx, [edi]
    add edi, 4
    dec ecx
    jnz L0
    mov eax, 0x55555555
    mov edi, W + 0x1000
    mov ecx, 1024
    call clock0
    repne scasb
    call clock1
    mov edi, W + 0x1000
    mov ecx, 512
    call clock0
    repne scasw
    call clock1
    mov edi, W + 0x1000
    mov ecx, 256
    call clock0
    repne scasd
    call clock1
    mov eax, 0x55555555
    mov byte [W + 0x1000 + 23], 0x55    ; a string of 23 characters
    mov edi, W + 0x1000
    or ecx, -1
    call clock0
    repne scasb
    call clock1

    mov eax, [V_FAIL]
    out DATA_PORT, eax
    test eax, eax
    jnz Z1
    mov al, 0x01
    out STATUS_PORT, al
    hlt
Z1: mov al, 0xFF
    out STATUS_PORT, al
    hlt

clock0:
    push eax
    in eax, CYCLE_PORT
    mov [V_T0], eax
    pop eax
    ret
clock1:
    push eax
    in eax, CYCLE_PORT
    sub eax, [V_T0]
    out TIME_PORT, eax
    pop eax
    ret

t_n:     dd 0, 1, 2, 40
t_lastp: dd 17, 9, 7
t_vi:    dd 0, 4, 20, 28, 36              ; (the short loop wants 16 bytes of room: it is entered from the third on)
t_vga:   dd 0xFFC0, 0xFFF0, 0x10000, 0x10042

; the scans around V_L (parts 2 to 4): t_vi[V_I] bytes of elements before it, the scan's end V_J - 3 elements from it
ends:
    FOR V_SZ, 0
B1: FOR V_PFX, 0
B2: FOR V_I, 0
B3: FOR V_J, 0
B4: call newacc
    mov dword [V_M], -1
    mov eax, [V_I]
    mov eax, [cs:t_vi + eax * 4]        ; the bytes before the end
    mov edx, [V_L]
    sub edx, eax
    mov [V_D], edx
    mov ecx, [V_SZ]
    shr eax, cl                         ; the elements before the end
    mov ebx, eax
    add eax, [V_J]
    sub eax, 3
    js near B7                          ; (the scan would end before its start)
    mov [V_P], eax
    add eax, 5
    mov [V_N], eax
    cmp dword [V_PART], 2
    je B6
    cmp [V_P], ebx
    jb B6                               ; it ends before
    mov [V_M], ebx                      ; or faults there
    mov dword [V_XVEC], 14
    mov dword [V_XCR2], W + 0x1000
    cmp dword [V_PART], 3
    je B6
    mov dword [V_XVEC], 13
B6: call scan
B7: NEXT V_J, 6, B4
    NEXT V_I, 4, B3
    NEXT V_PFX, 1, B2
    NEXT V_SZ, 2, B1
    ret

; a new accumulator, and the flags before the scan
newacc:
    inc dword [V_CNT]
    call rnd
    mov [V_ACC], eax
    mov dword [V_FL0], 2
    test eax, 0x100
    jz NA1
    mov dword [V_FL0], 0x8D7
NA1: ret

rnd:
    mov eax, [V_RND]
    imul eax, eax, 1664525
    add eax, 1013904223
    mov [V_RND], eax
    rol eax, 13
    ret

; one scan: the elements, REP SCAS, the model
scan:
    pushad
    mov ecx, [V_SZ]
    mov eax, [cs:t_bits + ecx * 4]
    mov [V_BITS], eax
    or eax, -1
    cmp dword [V_A16], 0
    je F00
    mov eax, 0xFFFF
F00: mov [V_MASK], eax
    mov ecx, [V_SZ]                     ; the elements from -4 to 4 behind the scan's end
    mov esi, 1
    shl esi, cl
    cmp dword [V_DF], 0
    je F0
    neg esi                             ; ESI: the step
F0: mov edi, esi
    shl edi, 2
    neg edi
    add edi, [V_D]                      ; EDI: the offset of element EBP
    mov eax, [V_N]
    cmp eax, [V_P]
    jbe F1
    mov eax, [V_P]
F1: add eax, 5
    mov [V_T0], eax
    mov ebp, -4
F2: mov eax, [V_RND]
    lea eax, [eax + eax * 4 + 0x3243F6A9]
    rol eax, 7
    mov [V_RND], eax
    mov ecx, eax
    shr ecx, 3
    and ecx, [V_BITS]
    mov edx, 1
    shl edx, cl                         ; one bit of the element
    mov ebx, 1                          ; EBX: 1 the element ends the scan, 0 it goes on
    cmp ebp, 0
    jl F3
    cmp ebp, [V_P]
    je F3
    jg F25
    xor ebx, ebx
    jmp short F3
F25: shr eax, 9                         ; behind the end: either
    and eax, 1
    mov ebx, eax
F3: mov eax, [V_ACC]
    cmp ebx, [V_PFX]                    ; REPNE ends at an equal element, REPE at a different one
    jne F4
    xor eax, edx                        ; (ends and REPE, goes on and REPNE: different)
F4: and edi, [V_MASK]
    cmp dword [V_SZ], 1
    jb F7
    je F8
    mov [edi + W], eax
    jmp short F9
F7: mov [edi + W], al
    jmp short F9
F8: mov [edi + W], ax
F9: add edi, esi
    inc ebp
    cmp ebp, [V_T0]
    jl F2
    mov dword [V_FN], 0
    cmp dword [V_PART], 3
    jne Q0
    mov dword [PT_BASE + 0x91 * 4], 0x00052062
    invlpg [W + 0x1000]
Q0: cmp dword [V_PART], 4
    jne Q1
    mov dword [V_ES], 0x18
Q1: mov ecx, [V_N]
    mov edi, [V_D]
    cmp dword [V_A16], 0
    jne Q2
    add edi, [V_OFS]
    jmp short Q3
Q2: and edi, 0xFFFF
    or ecx, 0x5A5A0000
    or edi, 0x1C1C0000
Q3: mov [V_CX0], ecx
    mov [V_DI0], edi
    mov es, [V_ES]
    cmp dword [V_ARM], 1
    jne Q4
    mov eax, [V_I]
    imul eax, eax, 11
    add eax, 25
    out SIG_CYC_PORT, ax
    sti
    mov al, 1
    out SIGNAL_PORT, al
Q4: mov edx, [V_SZ]
    mov eax, [V_A16]
    lea edx, [edx + eax * 4]
    mov eax, [V_PFX]
    lea edx, [edx * 2 + eax]
    mov edx, [cs:t_ins + edx * 4]
    mov [V_IP], edx
    mov eax, [V_FL0]
    or eax, [V_DF]
    cmp dword [V_ARM], 1
    jb Q6
    je Q5
    or eax, 0x100
    jmp short Q6
Q5: or eax, 0x200
Q6: push eax
    mov eax, [V_ACC]
    popfd
    jmp edx
i_bn: repne scasb
    jmp short i_x
i_be: repe scasb
    jmp short i_x
i_wn: repne scasw
    jmp short i_x
i_we: repe scasw
    jmp short i_x
i_dn: repne scasd
    jmp short i_x
i_de: repe scasd
    jmp short i_x
i16bn: a16 repne scasb
    jmp short i_x
i16be: a16 repe scasb
    jmp short i_x
i16wn: a16 repne scasw
    jmp short i_x
i16we: a16 repe scasw
    jmp short i_x
i16dn: a16 repne scasd
    jmp short i_x
i16de: a16 repe scasd
i_x:
    pushfd
    mov dword [V_IP], 0
    push dword 2
    popfd
    mov [V_GCX], ecx
    mov [V_GDI], edi
    pop eax
    and eax, 0x8D5
    mov [V_GFL], eax
    mov ax, 0x10
    mov es, ax
    cmp dword [V_PART], 3
    jne M0
    mov dword [PT_BASE + 0x91 * 4], 0x00052063
    invlpg [W + 0x1000]
M0: mov ecx, [V_N]                      ; the model: EBP the elements done
    xor ebp, ebp
    mov ebx, [V_FL0]
    and ebx, 0x8D5
    cmp dword [V_A16], 0
    jne near M1
    jecxz M8A
    mov edx, ecx                        ; 32-bit addresses: the flags of the last CMP go through LEA and JECXZ
    mov edi, [V_D]
    add edi, W
    mov eax, [V_ACC]
    cmp dword [V_PFX], 0
    jne near N5
    cmp dword [V_SZ], 1
    jb N1
    je N2
N3: cmp eax, [edi]
    lea edi, [edi + esi]
    lea ecx, [ecx - 1]
    je N9
    jecxz N9
    jmp short N3
N1: cmp al, [edi]
    lea edi, [edi + esi]
    lea ecx, [ecx - 1]
    je N9
    jecxz N9
    jmp short N1
N2: cmp ax, [edi]
    lea edi, [edi + esi]
    lea ecx, [ecx - 1]
    je N9
    jecxz N9
    jmp short N2
M8A: jmp M8
N5: cmp dword [V_SZ], 1
    jb N6
    je N7
N8: cmp eax, [edi]
    lea edi, [edi + esi]
    lea ecx, [ecx - 1]
    jne N9
    jecxz N9
    jmp short N8
N6: cmp al, [edi]
    lea edi, [edi + esi]
    lea ecx, [ecx - 1]
    jne N9
    jecxz N9
    jmp short N6
N7: cmp ax, [edi]
    lea edi, [edi + esi]
    lea ecx, [ecx - 1]
    jne N9
    jecxz N9
    jmp short N7
N9: pushfd
    pop ebx
    and ebx, 0x8D5
    mov ebp, edx
    sub ebp, ecx
    jmp M8
M1: test ecx, ecx
    jz M8
    push ecx
    mov ecx, [V_SZ]
    mov edi, ebp
    shl edi, cl
    pop ecx
    cmp dword [V_DF], 0
    je M2
    neg edi
M2: add edi, [V_D]
    cmp dword [V_A16], 0
    je M3
    and edi, 0xFFFF
M3: mov eax, [V_ACC]
    cmp dword [V_SZ], 1
    jb M4
    je M5
    cmp eax, [edi + W]
    jmp short M6
M4: cmp al, [edi + W]
    jmp short M6
M5: cmp ax, [edi + W]
M6: pushfd
    pop ebx
    and ebx, 0x8D5
    inc ebp
    dec ecx
    mov eax, ebx
    shr eax, 6
    and eax, 1
    cmp eax, [V_PFX]                    ; ZF = 0: REPNE goes on; 1: REPE
    je M1
M8: cmp ebx, [V_GFL]
    jne X1
    mov edx, [V_CX0]                    ; ECX
    sub edx, ebp
    cmp dword [V_A16], 0
    je M9
    mov edx, ebp
    neg edx
    add edx, [V_N]
    and edx, 0xFFFF
    or edx, 0x5A5A0000
M9: cmp edx, [V_GCX]
    jne X1
    push ecx
    mov ecx, [V_SZ]
    mov eax, ebp
    shl eax, cl
    pop ecx
    cmp dword [V_DF], 0
    je M10
    neg eax
M10: mov edx, [V_DI0]
    cmp dword [V_A16], 0
    jne M11
    add edx, eax
    jmp short M12
M11: add dx, ax
M12: cmp edx, [V_GDI]
    jne X1
    mov eax, [V_GFL]                    ; the faults
    call mix
    mov eax, [V_GCX]
    call mix
    mov eax, [V_GDI]
    call mix
    mov eax, [V_FN]
    call mix
    cmp dword [V_M], -1
    je X4
    cmp eax, 1
    jne X1
    mov eax, [V_FV]
    cmp eax, [V_XVEC]
    jne X1
    cmp dword [V_FE], 0
    jne X1
    cmp eax, 14
    jne X2
    mov eax, [V_FC]
    cmp eax, [V_XCR2]
    jne X1
X2: mov eax, [V_CX0]
    sub eax, [V_M]
    cmp eax, [V_FCX]
    jne X1
    mov eax, [V_M]
    mov ecx, [V_SZ]
    shl eax, cl
    add eax, [V_DI0]
    cmp eax, [V_FDI]
    je X9
X1: call failcase
    jmp short X9
X4: cmp eax, 0
    jne X1
X9: popad
    ret

t_bits: dd 7, 15, 31
t_ins:  dd i_bn, i_be, i_wn, i_we, i_dn, i_de, 0, 0, i16bn, i16be, i16wn, i16we, i16dn, i16de

; V_HASH <- rol(V_HASH, 7) xor EAX
mix:
    pushfd
    rol dword [V_HASH], 7
    xor [V_HASH], eax
    popfd
    ret

; V_FAIL |= 1 << part; the first wrong scan of a part to port 80h
failcase:
    pushfd
    pushad
    mov ecx, [V_PART]
    mov eax, 1
    shl eax, cl
    test [V_FAIL], eax
    jnz FC1
    or [V_FAIL], eax
    lea eax, [ecx + 0xEEEE0000]
    out TIME_PORT, eax
    mov eax, [V_SZ]
    shl eax, 4
    or eax, [V_PFX]
    out TIME_PORT, eax
    mov eax, [V_N]
    out TIME_PORT, eax
    mov eax, [V_P]
    out TIME_PORT, eax
    mov eax, [V_D]
    out TIME_PORT, eax
    mov eax, [V_GCX]
    out TIME_PORT, eax
    mov eax, [V_GDI]
    out TIME_PORT, eax
    mov eax, [V_GFL]
    out TIME_PORT, eax
    mov eax, [V_FN]
    out TIME_PORT, eax
FC1: popad
    popfd
    ret

runaway:
    mov eax, 0x5AEEEEEE
    out DATA_PORT, eax
    mov eax, [V_PART]
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

; #PF: page 91h whole again. #GP: ES flat. Then the instruction again
pf_handler:
    mov dword [V_FV], 14
    push eax
    mov eax, cr2
    mov [V_FC], eax
    mov dword [PT_BASE + 0x91 * 4], 0x00052063
    invlpg [eax]
    jmp short HF
gp_handler:
    mov dword [V_FV], 13
    push eax
    mov ax, 0x10
    mov es, ax
HF: mov eax, [esp + 4]
    mov [V_FE], eax
    mov eax, [esp + 8]
    cmp eax, [V_IP]                     ; only the scans may fault
    jne runaway
    mov [V_FCX], ecx
    mov [V_FDI], edi
    inc dword [V_FN]
    cmp dword [V_FN], 4
    ja runaway
    pop eax
    add esp, 4
    iretd

; INTR and #DB: inside the scan, EDI has moved by the elements taken off ECX
irq_handler:
    push eax
    mov eax, [esp + 4]
    cmp eax, [V_IP]
    jne IR2
    inc dword [V_MID]
    call bound
IR2: pop eax
    iretd
db_handler:
    push eax
    mov eax, [esp + 4]
    cmp eax, [V_IP]
    jne IR2
    call bound
    pop eax
    iretd
bound:
    push edx
    push ecx
    mov eax, [V_CX0]
    sub eax, ecx
    mov ecx, [V_SZ]
    shl eax, cl
    mov edx, edi
    sub edx, [V_DI0]
    cmp eax, edx
    je BD1
    inc dword [V_VIOL]
BD1: pop ecx
    pop edx
    ret
