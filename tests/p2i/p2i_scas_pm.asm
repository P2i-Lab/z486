; p2i_scas_pm.asm (written by gen_p2i_scas.py; edit_r1_scas, REP SCAS in six words per element)
; Protected mode, 32-bit code (CS / DS / SS base 10000h). The twelve forms (16-bit address
; via 67) with DF = 0 and 1 over six scenarios (count 0 -- with a16 ECX = 10000h, CX = 0 --,
; one element, stop in the middle, at the last element, a count above 16 bits: ECX =
; 10000h with a32, ECX = 10003h with a16, a misaligned start); ES flat (a32) or base 70000h
; limit FFFFh (a16, DI wrapping); #GP(0) at a byte-granular limit (later element,
; misaligned, a16 word at FFFF, EDI wrapping below 0), null ES with ECX = 0 (no access) and
; ECX = 2 (#GP); data breakpoints (R/W 11, LEN 1 / 2 / 4) on an element in the middle (the
; #DB comes after its iteration, frame EIP = the instruction, which resumes), on the last
; element and on the stopping element (normal end, frame EIP = the next instruction).
; Records: {0, ECX, EDI, FLAGS}; #GP {0Dh, ECX, EDI, FLAGS}, {faults, frame EIP, error
; code, 0}; #DB {1, ECX, EDI, DR6 & 0Fh}, {traps, frame EIP, FLAGS, RF (not compared)}.
; Results: groups of four words to port E4 (compared with the model of the generator),
; last {FFFF, mismatches, 0, 0}; then 01 (no mismatch) or FF to port E0.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
SIGNAL_PORT equ 0xE8
SIGNAL_CYCLES_PORT equ 0xEC
SIGNAL_INSTR_PORT equ 0xF0
SIGNAL_VECTOR_PORT equ 0xF4

start:
    cli
    cld
    lgdt [cs:gdt_desc]
    lidt [cs:idt_desc]
    mov eax, cr0
    or eax, 1
    mov cr0, eax
    db 0x66, 0xEA
    dd pm32
    dw 0x0008

BITS 32
pm32:
    mov ax, 0x10
    mov ds, ax
    mov ss, ax
    mov esp, 0xF000
    mov ax, 0x18
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov dword [mism], 0

; case 0: REPNE SCASB a16 DF=0 ECX=00010000 EDI=5A5A0410, ES 20h, count 0
c0:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b0_0
    mov edi, 0x0007040F
    mov ecx, 2
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00010000
    mov edi, 0x5A5A0410
    push dword 0x00000897
    popfd
    call f_ne1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e0
    call emit_cmp

; case 1: REPNE SCASB a16 DF=0 ECX=A5A50001 EDI=5A5A0510, ES 20h, 1, stops
c1:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b1_0
    mov edi, 0x0007050F
    mov ecx, 3
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50001
    mov edi, 0x5A5A0510
    push dword 0x00000897
    popfd
    call f_ne1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e1
    call emit_cmp

; case 2: REPNE SCASB a16 DF=0 ECX=A5A50005 EDI=5A5A0610, ES 20h, 5, stops at 2
c2:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b2_0
    mov edi, 0x0007060F
    mov ecx, 7
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A0610
    push dword 0x00000897
    popfd
    call f_ne1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e2
    call emit_cmp

; case 3: REPNE SCASB a16 DF=0 ECX=A5A50007 EDI=5A5A0710, ES 20h, 7, stops at the last
c3:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b3_0
    mov edi, 0x0007070F
    mov ecx, 9
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50007
    mov edi, 0x5A5A0710
    push dword 0x00000897
    popfd
    call f_ne1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e3
    call emit_cmp

; case 4: REPNE SCASB a16 DF=0 ECX=00010003 EDI=5A5A0810, ES 20h, count above 16 bits
c4:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b4_0
    mov edi, 0x0007080F
    mov ecx, 5
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00010003
    mov edi, 0x5A5A0810
    push dword 0x00000897
    popfd
    call f_ne1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e4
    call emit_cmp

; case 5: REPNE SCASB a16 DF=0 ECX=A5A50005 EDI=5A5A0911, ES 20h, 5 misaligned, stops at 3
c5:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b5_0
    mov edi, 0x00070910
    mov ecx, 7
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A0911
    push dword 0x00000897
    popfd
    call f_ne1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e5
    call emit_cmp

; case 6: REPNE SCASB a16 DF=1 ECX=00010000 EDI=5A5A04E0, ES 20h, count 0
c6:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b6_0
    mov edi, 0x000704E0
    mov ecx, 2
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00010000
    mov edi, 0x5A5A04E0
    push dword 0x00000C97
    popfd
    call f_ne1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e6
    call emit_cmp

; case 7: REPNE SCASB a16 DF=1 ECX=A5A50001 EDI=5A5A05E0, ES 20h, 1, stops
c7:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b7_0
    mov edi, 0x000705DF
    mov ecx, 3
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50001
    mov edi, 0x5A5A05E0
    push dword 0x00000C97
    popfd
    call f_ne1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e7
    call emit_cmp

; case 8: REPNE SCASB a16 DF=1 ECX=A5A50005 EDI=5A5A06E0, ES 20h, 5, stops at 2
c8:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b8_0
    mov edi, 0x000706DB
    mov ecx, 7
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A06E0
    push dword 0x00000C97
    popfd
    call f_ne1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e8
    call emit_cmp

; case 9: REPNE SCASB a16 DF=1 ECX=A5A50007 EDI=5A5A07E0, ES 20h, 7, stops at the last
c9:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b9_0
    mov edi, 0x000707D9
    mov ecx, 9
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50007
    mov edi, 0x5A5A07E0
    push dword 0x00000C97
    popfd
    call f_ne1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e9
    call emit_cmp

; case 10: REPNE SCASB a16 DF=1 ECX=00010003 EDI=5A5A08E0, ES 20h, count above 16 bits
c10:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b10_0
    mov edi, 0x000708DD
    mov ecx, 5
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00010003
    mov edi, 0x5A5A08E0
    push dword 0x00000C97
    popfd
    call f_ne1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e10
    call emit_cmp

; case 11: REPNE SCASB a16 DF=1 ECX=A5A50005 EDI=5A5A09E1, ES 20h, 5 misaligned, stops at 3
c11:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b11_0
    mov edi, 0x000709DC
    mov ecx, 7
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A09E1
    push dword 0x00000C97
    popfd
    call f_ne1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e11
    call emit_cmp

; case 12: REPNE SCASB a32 DF=0 ECX=00000000 EDI=00060010, ES 18h, count 0
c12:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b12_0
    mov edi, 0x0006000F
    mov ecx, 2
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000000
    mov edi, 0x00060010
    push dword 0x00000897
    popfd
    call f_ne1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e12
    call emit_cmp

; case 13: REPNE SCASB a32 DF=0 ECX=00000001 EDI=00060110, ES 18h, 1, stops
c13:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b13_0
    mov edi, 0x0006010F
    mov ecx, 3
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000001
    mov edi, 0x00060110
    push dword 0x00000897
    popfd
    call f_ne1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e13
    call emit_cmp

; case 14: REPNE SCASB a32 DF=0 ECX=00000005 EDI=00060210, ES 18h, 5, stops at 2
c14:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b14_0
    mov edi, 0x0006020F
    mov ecx, 7
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000005
    mov edi, 0x00060210
    push dword 0x00000897
    popfd
    call f_ne1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e14
    call emit_cmp

; case 15: REPNE SCASB a32 DF=0 ECX=00000007 EDI=00060310, ES 18h, 7, stops at the last
c15:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b15_0
    mov edi, 0x0006030F
    mov ecx, 9
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000007
    mov edi, 0x00060310
    push dword 0x00000897
    popfd
    call f_ne1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e15
    call emit_cmp

; case 16: REPNE SCASB a32 DF=0 ECX=00010000 EDI=00060410, ES 18h, count above 16 bits
c16:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b16_0
    mov edi, 0x0006040F
    mov ecx, 9
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00010000
    mov edi, 0x00060410
    push dword 0x00000897
    popfd
    call f_ne1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e16
    call emit_cmp

; case 17: REPNE SCASB a32 DF=0 ECX=00000005 EDI=00060511, ES 18h, 5 misaligned, stops at 3
c17:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b17_0
    mov edi, 0x00060510
    mov ecx, 7
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000005
    mov edi, 0x00060511
    push dword 0x00000897
    popfd
    call f_ne1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e17
    call emit_cmp

; case 18: REPNE SCASB a32 DF=1 ECX=00000000 EDI=000600E0, ES 18h, count 0
c18:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b18_0
    mov edi, 0x000600E0
    mov ecx, 2
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000000
    mov edi, 0x000600E0
    push dword 0x00000C97
    popfd
    call f_ne1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e18
    call emit_cmp

; case 19: REPNE SCASB a32 DF=1 ECX=00000001 EDI=000601E0, ES 18h, 1, stops
c19:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b19_0
    mov edi, 0x000601DF
    mov ecx, 3
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000001
    mov edi, 0x000601E0
    push dword 0x00000C97
    popfd
    call f_ne1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e19
    call emit_cmp

; case 20: REPNE SCASB a32 DF=1 ECX=00000005 EDI=000602E0, ES 18h, 5, stops at 2
c20:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b20_0
    mov edi, 0x000602DB
    mov ecx, 7
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000005
    mov edi, 0x000602E0
    push dword 0x00000C97
    popfd
    call f_ne1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e20
    call emit_cmp

; case 21: REPNE SCASB a32 DF=1 ECX=00000007 EDI=000603E0, ES 18h, 7, stops at the last
c21:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b21_0
    mov edi, 0x000603D9
    mov ecx, 9
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000007
    mov edi, 0x000603E0
    push dword 0x00000C97
    popfd
    call f_ne1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e21
    call emit_cmp

; case 22: REPNE SCASB a32 DF=1 ECX=00010000 EDI=000604E0, ES 18h, count above 16 bits
c22:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b22_0
    mov edi, 0x000604D9
    mov ecx, 9
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00010000
    mov edi, 0x000604E0
    push dword 0x00000C97
    popfd
    call f_ne1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e22
    call emit_cmp

; case 23: REPNE SCASB a32 DF=1 ECX=00000005 EDI=000605E1, ES 18h, 5 misaligned, stops at 3
c23:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b23_0
    mov edi, 0x000605DC
    mov ecx, 7
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000005
    mov edi, 0x000605E1
    push dword 0x00000C97
    popfd
    call f_ne1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e23
    call emit_cmp

; case 24: REPNE SCASW a16 DF=0 ECX=00010000 EDI=5A5A0410, ES 20h, count 0
c24:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b24_0
    mov edi, 0x0007040E
    mov ecx, 4
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00010000
    mov edi, 0x5A5A0410
    push dword 0x00000897
    popfd
    call f_ne2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e24
    call emit_cmp

; case 25: REPNE SCASW a16 DF=0 ECX=A5A50001 EDI=5A5A0510, ES 20h, 1, stops
c25:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b25_0
    mov edi, 0x0007050E
    mov ecx, 6
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50001
    mov edi, 0x5A5A0510
    push dword 0x00000897
    popfd
    call f_ne2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e25
    call emit_cmp

; case 26: REPNE SCASW a16 DF=0 ECX=A5A50005 EDI=5A5A0610, ES 20h, 5, stops at 2
c26:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b26_0
    mov edi, 0x0007060E
    mov ecx, 14
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A0610
    push dword 0x00000897
    popfd
    call f_ne2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e26
    call emit_cmp

; case 27: REPNE SCASW a16 DF=0 ECX=A5A50007 EDI=5A5A0710, ES 20h, 7, stops at the last
c27:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b27_0
    mov edi, 0x0007070E
    mov ecx, 18
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50007
    mov edi, 0x5A5A0710
    push dword 0x00000897
    popfd
    call f_ne2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e27
    call emit_cmp

; case 28: REPNE SCASW a16 DF=0 ECX=00010003 EDI=5A5A0810, ES 20h, count above 16 bits
c28:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b28_0
    mov edi, 0x0007080E
    mov ecx, 10
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00010003
    mov edi, 0x5A5A0810
    push dword 0x00000897
    popfd
    call f_ne2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e28
    call emit_cmp

; case 29: REPNE SCASW a16 DF=0 ECX=A5A50005 EDI=5A5A0911, ES 20h, 5 misaligned, stops at 3
c29:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b29_0
    mov edi, 0x0007090F
    mov ecx, 14
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A0911
    push dword 0x00000897
    popfd
    call f_ne2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e29
    call emit_cmp

; case 30: REPNE SCASW a16 DF=1 ECX=00010000 EDI=5A5A04E0, ES 20h, count 0
c30:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b30_0
    mov edi, 0x000704E0
    mov ecx, 4
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00010000
    mov edi, 0x5A5A04E0
    push dword 0x00000C97
    popfd
    call f_ne2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e30
    call emit_cmp

; case 31: REPNE SCASW a16 DF=1 ECX=A5A50001 EDI=5A5A05E0, ES 20h, 1, stops
c31:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b31_0
    mov edi, 0x000705DE
    mov ecx, 6
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50001
    mov edi, 0x5A5A05E0
    push dword 0x00000C97
    popfd
    call f_ne2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e31
    call emit_cmp

; case 32: REPNE SCASW a16 DF=1 ECX=A5A50005 EDI=5A5A06E0, ES 20h, 5, stops at 2
c32:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b32_0
    mov edi, 0x000706D6
    mov ecx, 14
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A06E0
    push dword 0x00000C97
    popfd
    call f_ne2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e32
    call emit_cmp

; case 33: REPNE SCASW a16 DF=1 ECX=A5A50007 EDI=5A5A07E0, ES 20h, 7, stops at the last
c33:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b33_0
    mov edi, 0x000707D2
    mov ecx, 18
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50007
    mov edi, 0x5A5A07E0
    push dword 0x00000C97
    popfd
    call f_ne2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e33
    call emit_cmp

; case 34: REPNE SCASW a16 DF=1 ECX=00010003 EDI=5A5A08E0, ES 20h, count above 16 bits
c34:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b34_0
    mov edi, 0x000708DA
    mov ecx, 10
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00010003
    mov edi, 0x5A5A08E0
    push dword 0x00000C97
    popfd
    call f_ne2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e34
    call emit_cmp

; case 35: REPNE SCASW a16 DF=1 ECX=A5A50005 EDI=5A5A09E1, ES 20h, 5 misaligned, stops at 3
c35:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b35_0
    mov edi, 0x000709D7
    mov ecx, 14
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A09E1
    push dword 0x00000C97
    popfd
    call f_ne2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e35
    call emit_cmp

; case 36: REPNE SCASW a32 DF=0 ECX=00000000 EDI=00060010, ES 18h, count 0
c36:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b36_0
    mov edi, 0x0006000E
    mov ecx, 4
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000000
    mov edi, 0x00060010
    push dword 0x00000897
    popfd
    call f_ne2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e36
    call emit_cmp

; case 37: REPNE SCASW a32 DF=0 ECX=00000001 EDI=00060110, ES 18h, 1, stops
c37:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b37_0
    mov edi, 0x0006010E
    mov ecx, 6
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000001
    mov edi, 0x00060110
    push dword 0x00000897
    popfd
    call f_ne2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e37
    call emit_cmp

; case 38: REPNE SCASW a32 DF=0 ECX=00000005 EDI=00060210, ES 18h, 5, stops at 2
c38:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b38_0
    mov edi, 0x0006020E
    mov ecx, 14
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000005
    mov edi, 0x00060210
    push dword 0x00000897
    popfd
    call f_ne2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e38
    call emit_cmp

; case 39: REPNE SCASW a32 DF=0 ECX=00000007 EDI=00060310, ES 18h, 7, stops at the last
c39:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b39_0
    mov edi, 0x0006030E
    mov ecx, 18
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000007
    mov edi, 0x00060310
    push dword 0x00000897
    popfd
    call f_ne2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e39
    call emit_cmp

; case 40: REPNE SCASW a32 DF=0 ECX=00010000 EDI=00060410, ES 18h, count above 16 bits
c40:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b40_0
    mov edi, 0x0006040E
    mov ecx, 18
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00010000
    mov edi, 0x00060410
    push dword 0x00000897
    popfd
    call f_ne2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e40
    call emit_cmp

; case 41: REPNE SCASW a32 DF=0 ECX=00000005 EDI=00060511, ES 18h, 5 misaligned, stops at 3
c41:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b41_0
    mov edi, 0x0006050F
    mov ecx, 14
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000005
    mov edi, 0x00060511
    push dword 0x00000897
    popfd
    call f_ne2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e41
    call emit_cmp

; case 42: REPNE SCASW a32 DF=1 ECX=00000000 EDI=000600E0, ES 18h, count 0
c42:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b42_0
    mov edi, 0x000600E0
    mov ecx, 4
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000000
    mov edi, 0x000600E0
    push dword 0x00000C97
    popfd
    call f_ne2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e42
    call emit_cmp

; case 43: REPNE SCASW a32 DF=1 ECX=00000001 EDI=000601E0, ES 18h, 1, stops
c43:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b43_0
    mov edi, 0x000601DE
    mov ecx, 6
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000001
    mov edi, 0x000601E0
    push dword 0x00000C97
    popfd
    call f_ne2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e43
    call emit_cmp

; case 44: REPNE SCASW a32 DF=1 ECX=00000005 EDI=000602E0, ES 18h, 5, stops at 2
c44:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b44_0
    mov edi, 0x000602D6
    mov ecx, 14
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000005
    mov edi, 0x000602E0
    push dword 0x00000C97
    popfd
    call f_ne2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e44
    call emit_cmp

; case 45: REPNE SCASW a32 DF=1 ECX=00000007 EDI=000603E0, ES 18h, 7, stops at the last
c45:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b45_0
    mov edi, 0x000603D2
    mov ecx, 18
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000007
    mov edi, 0x000603E0
    push dword 0x00000C97
    popfd
    call f_ne2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e45
    call emit_cmp

; case 46: REPNE SCASW a32 DF=1 ECX=00010000 EDI=000604E0, ES 18h, count above 16 bits
c46:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b46_0
    mov edi, 0x000604D2
    mov ecx, 18
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00010000
    mov edi, 0x000604E0
    push dword 0x00000C97
    popfd
    call f_ne2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e46
    call emit_cmp

; case 47: REPNE SCASW a32 DF=1 ECX=00000005 EDI=000605E1, ES 18h, 5 misaligned, stops at 3
c47:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b47_0
    mov edi, 0x000605D7
    mov ecx, 14
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000005
    mov edi, 0x000605E1
    push dword 0x00000C97
    popfd
    call f_ne2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e47
    call emit_cmp

; case 48: REPNE SCASD a16 DF=0 ECX=00010000 EDI=5A5A0410, ES 20h, count 0
c48:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b48_0
    mov edi, 0x0007040C
    mov ecx, 8
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00010000
    mov edi, 0x5A5A0410
    push dword 0x00000897
    popfd
    call f_ne4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e48
    call emit_cmp

; case 49: REPNE SCASD a16 DF=0 ECX=A5A50001 EDI=5A5A0510, ES 20h, 1, stops
c49:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b49_0
    mov edi, 0x0007050C
    mov ecx, 12
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50001
    mov edi, 0x5A5A0510
    push dword 0x00000897
    popfd
    call f_ne4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e49
    call emit_cmp

; case 50: REPNE SCASD a16 DF=0 ECX=A5A50005 EDI=5A5A0610, ES 20h, 5, stops at 2
c50:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b50_0
    mov edi, 0x0007060C
    mov ecx, 28
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A0610
    push dword 0x00000897
    popfd
    call f_ne4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e50
    call emit_cmp

; case 51: REPNE SCASD a16 DF=0 ECX=A5A50007 EDI=5A5A0710, ES 20h, 7, stops at the last
c51:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b51_0
    mov edi, 0x0007070C
    mov ecx, 36
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50007
    mov edi, 0x5A5A0710
    push dword 0x00000897
    popfd
    call f_ne4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e51
    call emit_cmp

; case 52: REPNE SCASD a16 DF=0 ECX=00010003 EDI=5A5A0810, ES 20h, count above 16 bits
c52:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b52_0
    mov edi, 0x0007080C
    mov ecx, 20
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00010003
    mov edi, 0x5A5A0810
    push dword 0x00000897
    popfd
    call f_ne4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e52
    call emit_cmp

; case 53: REPNE SCASD a16 DF=0 ECX=A5A50005 EDI=5A5A0911, ES 20h, 5 misaligned, stops at 3
c53:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b53_0
    mov edi, 0x0007090D
    mov ecx, 28
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A0911
    push dword 0x00000897
    popfd
    call f_ne4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e53
    call emit_cmp

; case 54: REPNE SCASD a16 DF=1 ECX=00010000 EDI=5A5A04E0, ES 20h, count 0
c54:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b54_0
    mov edi, 0x000704E0
    mov ecx, 8
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00010000
    mov edi, 0x5A5A04E0
    push dword 0x00000C97
    popfd
    call f_ne4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e54
    call emit_cmp

; case 55: REPNE SCASD a16 DF=1 ECX=A5A50001 EDI=5A5A05E0, ES 20h, 1, stops
c55:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b55_0
    mov edi, 0x000705DC
    mov ecx, 12
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50001
    mov edi, 0x5A5A05E0
    push dword 0x00000C97
    popfd
    call f_ne4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e55
    call emit_cmp

; case 56: REPNE SCASD a16 DF=1 ECX=A5A50005 EDI=5A5A06E0, ES 20h, 5, stops at 2
c56:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b56_0
    mov edi, 0x000706CC
    mov ecx, 28
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A06E0
    push dword 0x00000C97
    popfd
    call f_ne4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e56
    call emit_cmp

; case 57: REPNE SCASD a16 DF=1 ECX=A5A50007 EDI=5A5A07E0, ES 20h, 7, stops at the last
c57:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b57_0
    mov edi, 0x000707C4
    mov ecx, 36
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50007
    mov edi, 0x5A5A07E0
    push dword 0x00000C97
    popfd
    call f_ne4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e57
    call emit_cmp

; case 58: REPNE SCASD a16 DF=1 ECX=00010003 EDI=5A5A08E0, ES 20h, count above 16 bits
c58:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b58_0
    mov edi, 0x000708D4
    mov ecx, 20
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00010003
    mov edi, 0x5A5A08E0
    push dword 0x00000C97
    popfd
    call f_ne4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e58
    call emit_cmp

; case 59: REPNE SCASD a16 DF=1 ECX=A5A50005 EDI=5A5A09E1, ES 20h, 5 misaligned, stops at 3
c59:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b59_0
    mov edi, 0x000709CD
    mov ecx, 28
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A09E1
    push dword 0x00000C97
    popfd
    call f_ne4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e59
    call emit_cmp

; case 60: REPNE SCASD a32 DF=0 ECX=00000000 EDI=00060010, ES 18h, count 0
c60:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b60_0
    mov edi, 0x0006000C
    mov ecx, 8
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000000
    mov edi, 0x00060010
    push dword 0x00000897
    popfd
    call f_ne4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e60
    call emit_cmp

; case 61: REPNE SCASD a32 DF=0 ECX=00000001 EDI=00060110, ES 18h, 1, stops
c61:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b61_0
    mov edi, 0x0006010C
    mov ecx, 12
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000001
    mov edi, 0x00060110
    push dword 0x00000897
    popfd
    call f_ne4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e61
    call emit_cmp

; case 62: REPNE SCASD a32 DF=0 ECX=00000005 EDI=00060210, ES 18h, 5, stops at 2
c62:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b62_0
    mov edi, 0x0006020C
    mov ecx, 28
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000005
    mov edi, 0x00060210
    push dword 0x00000897
    popfd
    call f_ne4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e62
    call emit_cmp

; case 63: REPNE SCASD a32 DF=0 ECX=00000007 EDI=00060310, ES 18h, 7, stops at the last
c63:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b63_0
    mov edi, 0x0006030C
    mov ecx, 36
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000007
    mov edi, 0x00060310
    push dword 0x00000897
    popfd
    call f_ne4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e63
    call emit_cmp

; case 64: REPNE SCASD a32 DF=0 ECX=00010000 EDI=00060410, ES 18h, count above 16 bits
c64:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b64_0
    mov edi, 0x0006040C
    mov ecx, 36
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00010000
    mov edi, 0x00060410
    push dword 0x00000897
    popfd
    call f_ne4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e64
    call emit_cmp

; case 65: REPNE SCASD a32 DF=0 ECX=00000005 EDI=00060511, ES 18h, 5 misaligned, stops at 3
c65:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b65_0
    mov edi, 0x0006050D
    mov ecx, 28
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000005
    mov edi, 0x00060511
    push dword 0x00000897
    popfd
    call f_ne4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e65
    call emit_cmp

; case 66: REPNE SCASD a32 DF=1 ECX=00000000 EDI=000600E0, ES 18h, count 0
c66:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b66_0
    mov edi, 0x000600E0
    mov ecx, 8
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000000
    mov edi, 0x000600E0
    push dword 0x00000C97
    popfd
    call f_ne4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e66
    call emit_cmp

; case 67: REPNE SCASD a32 DF=1 ECX=00000001 EDI=000601E0, ES 18h, 1, stops
c67:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b67_0
    mov edi, 0x000601DC
    mov ecx, 12
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000001
    mov edi, 0x000601E0
    push dword 0x00000C97
    popfd
    call f_ne4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e67
    call emit_cmp

; case 68: REPNE SCASD a32 DF=1 ECX=00000005 EDI=000602E0, ES 18h, 5, stops at 2
c68:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b68_0
    mov edi, 0x000602CC
    mov ecx, 28
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000005
    mov edi, 0x000602E0
    push dword 0x00000C97
    popfd
    call f_ne4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e68
    call emit_cmp

; case 69: REPNE SCASD a32 DF=1 ECX=00000007 EDI=000603E0, ES 18h, 7, stops at the last
c69:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b69_0
    mov edi, 0x000603C4
    mov ecx, 36
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000007
    mov edi, 0x000603E0
    push dword 0x00000C97
    popfd
    call f_ne4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e69
    call emit_cmp

; case 70: REPNE SCASD a32 DF=1 ECX=00010000 EDI=000604E0, ES 18h, count above 16 bits
c70:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b70_0
    mov edi, 0x000604C4
    mov ecx, 36
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00010000
    mov edi, 0x000604E0
    push dword 0x00000C97
    popfd
    call f_ne4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e70
    call emit_cmp

; case 71: REPNE SCASD a32 DF=1 ECX=00000005 EDI=000605E1, ES 18h, 5 misaligned, stops at 3
c71:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b71_0
    mov edi, 0x000605CD
    mov ecx, 28
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000005
    mov edi, 0x000605E1
    push dword 0x00000C97
    popfd
    call f_ne4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e71
    call emit_cmp

; case 72: REPE SCASB a16 DF=0 ECX=00010000 EDI=5A5A0410, ES 20h, count 0
c72:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b72_0
    mov edi, 0x0007040F
    mov ecx, 2
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00010000
    mov edi, 0x5A5A0410
    push dword 0x00000897
    popfd
    call f_e1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e72
    call emit_cmp

; case 73: REPE SCASB a16 DF=0 ECX=A5A50001 EDI=5A5A0510, ES 20h, 1, stops
c73:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b73_0
    mov edi, 0x0007050F
    mov ecx, 3
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50001
    mov edi, 0x5A5A0510
    push dword 0x00000897
    popfd
    call f_e1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e73
    call emit_cmp

; case 74: REPE SCASB a16 DF=0 ECX=A5A50005 EDI=5A5A0610, ES 20h, 5, stops at 2
c74:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b74_0
    mov edi, 0x0007060F
    mov ecx, 7
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A0610
    push dword 0x00000897
    popfd
    call f_e1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e74
    call emit_cmp

; case 75: REPE SCASB a16 DF=0 ECX=A5A50007 EDI=5A5A0710, ES 20h, 7, stops at the last
c75:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b75_0
    mov edi, 0x0007070F
    mov ecx, 9
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50007
    mov edi, 0x5A5A0710
    push dword 0x00000897
    popfd
    call f_e1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e75
    call emit_cmp

; case 76: REPE SCASB a16 DF=0 ECX=00010003 EDI=5A5A0810, ES 20h, count above 16 bits
c76:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b76_0
    mov edi, 0x0007080F
    mov ecx, 5
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00010003
    mov edi, 0x5A5A0810
    push dword 0x00000897
    popfd
    call f_e1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e76
    call emit_cmp

; case 77: REPE SCASB a16 DF=0 ECX=A5A50005 EDI=5A5A0911, ES 20h, 5 misaligned, stops at 3
c77:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b77_0
    mov edi, 0x00070910
    mov ecx, 7
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A0911
    push dword 0x00000897
    popfd
    call f_e1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e77
    call emit_cmp

; case 78: REPE SCASB a16 DF=1 ECX=00010000 EDI=5A5A04E0, ES 20h, count 0
c78:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b78_0
    mov edi, 0x000704E0
    mov ecx, 2
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00010000
    mov edi, 0x5A5A04E0
    push dword 0x00000C97
    popfd
    call f_e1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e78
    call emit_cmp

; case 79: REPE SCASB a16 DF=1 ECX=A5A50001 EDI=5A5A05E0, ES 20h, 1, stops
c79:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b79_0
    mov edi, 0x000705DF
    mov ecx, 3
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50001
    mov edi, 0x5A5A05E0
    push dword 0x00000C97
    popfd
    call f_e1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e79
    call emit_cmp

; case 80: REPE SCASB a16 DF=1 ECX=A5A50005 EDI=5A5A06E0, ES 20h, 5, stops at 2
c80:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b80_0
    mov edi, 0x000706DB
    mov ecx, 7
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A06E0
    push dword 0x00000C97
    popfd
    call f_e1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e80
    call emit_cmp

; case 81: REPE SCASB a16 DF=1 ECX=A5A50007 EDI=5A5A07E0, ES 20h, 7, stops at the last
c81:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b81_0
    mov edi, 0x000707D9
    mov ecx, 9
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50007
    mov edi, 0x5A5A07E0
    push dword 0x00000C97
    popfd
    call f_e1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e81
    call emit_cmp

; case 82: REPE SCASB a16 DF=1 ECX=00010003 EDI=5A5A08E0, ES 20h, count above 16 bits
c82:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b82_0
    mov edi, 0x000708DD
    mov ecx, 5
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00010003
    mov edi, 0x5A5A08E0
    push dword 0x00000C97
    popfd
    call f_e1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e82
    call emit_cmp

; case 83: REPE SCASB a16 DF=1 ECX=A5A50005 EDI=5A5A09E1, ES 20h, 5 misaligned, stops at 3
c83:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b83_0
    mov edi, 0x000709DC
    mov ecx, 7
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A09E1
    push dword 0x00000C97
    popfd
    call f_e1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e83
    call emit_cmp

; case 84: REPE SCASB a32 DF=0 ECX=00000000 EDI=00060010, ES 18h, count 0
c84:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b84_0
    mov edi, 0x0006000F
    mov ecx, 2
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000000
    mov edi, 0x00060010
    push dword 0x00000897
    popfd
    call f_e1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e84
    call emit_cmp

; case 85: REPE SCASB a32 DF=0 ECX=00000001 EDI=00060110, ES 18h, 1, stops
c85:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b85_0
    mov edi, 0x0006010F
    mov ecx, 3
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000001
    mov edi, 0x00060110
    push dword 0x00000897
    popfd
    call f_e1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e85
    call emit_cmp

; case 86: REPE SCASB a32 DF=0 ECX=00000005 EDI=00060210, ES 18h, 5, stops at 2
c86:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b86_0
    mov edi, 0x0006020F
    mov ecx, 7
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000005
    mov edi, 0x00060210
    push dword 0x00000897
    popfd
    call f_e1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e86
    call emit_cmp

; case 87: REPE SCASB a32 DF=0 ECX=00000007 EDI=00060310, ES 18h, 7, stops at the last
c87:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b87_0
    mov edi, 0x0006030F
    mov ecx, 9
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000007
    mov edi, 0x00060310
    push dword 0x00000897
    popfd
    call f_e1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e87
    call emit_cmp

; case 88: REPE SCASB a32 DF=0 ECX=00010000 EDI=00060410, ES 18h, count above 16 bits
c88:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b88_0
    mov edi, 0x0006040F
    mov ecx, 9
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00010000
    mov edi, 0x00060410
    push dword 0x00000897
    popfd
    call f_e1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e88
    call emit_cmp

; case 89: REPE SCASB a32 DF=0 ECX=00000005 EDI=00060511, ES 18h, 5 misaligned, stops at 3
c89:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b89_0
    mov edi, 0x00060510
    mov ecx, 7
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000005
    mov edi, 0x00060511
    push dword 0x00000897
    popfd
    call f_e1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e89
    call emit_cmp

; case 90: REPE SCASB a32 DF=1 ECX=00000000 EDI=000600E0, ES 18h, count 0
c90:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b90_0
    mov edi, 0x000600E0
    mov ecx, 2
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000000
    mov edi, 0x000600E0
    push dword 0x00000C97
    popfd
    call f_e1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e90
    call emit_cmp

; case 91: REPE SCASB a32 DF=1 ECX=00000001 EDI=000601E0, ES 18h, 1, stops
c91:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b91_0
    mov edi, 0x000601DF
    mov ecx, 3
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000001
    mov edi, 0x000601E0
    push dword 0x00000C97
    popfd
    call f_e1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e91
    call emit_cmp

; case 92: REPE SCASB a32 DF=1 ECX=00000005 EDI=000602E0, ES 18h, 5, stops at 2
c92:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b92_0
    mov edi, 0x000602DB
    mov ecx, 7
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000005
    mov edi, 0x000602E0
    push dword 0x00000C97
    popfd
    call f_e1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e92
    call emit_cmp

; case 93: REPE SCASB a32 DF=1 ECX=00000007 EDI=000603E0, ES 18h, 7, stops at the last
c93:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b93_0
    mov edi, 0x000603D9
    mov ecx, 9
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000007
    mov edi, 0x000603E0
    push dword 0x00000C97
    popfd
    call f_e1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e93
    call emit_cmp

; case 94: REPE SCASB a32 DF=1 ECX=00010000 EDI=000604E0, ES 18h, count above 16 bits
c94:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b94_0
    mov edi, 0x000604D9
    mov ecx, 9
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00010000
    mov edi, 0x000604E0
    push dword 0x00000C97
    popfd
    call f_e1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e94
    call emit_cmp

; case 95: REPE SCASB a32 DF=1 ECX=00000005 EDI=000605E1, ES 18h, 5 misaligned, stops at 3
c95:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b95_0
    mov edi, 0x000605DC
    mov ecx, 7
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000005
    mov edi, 0x000605E1
    push dword 0x00000C97
    popfd
    call f_e1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e95
    call emit_cmp

; case 96: REPE SCASW a16 DF=0 ECX=00010000 EDI=5A5A0410, ES 20h, count 0
c96:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b96_0
    mov edi, 0x0007040E
    mov ecx, 4
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00010000
    mov edi, 0x5A5A0410
    push dword 0x00000897
    popfd
    call f_e2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e96
    call emit_cmp

; case 97: REPE SCASW a16 DF=0 ECX=A5A50001 EDI=5A5A0510, ES 20h, 1, stops
c97:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b97_0
    mov edi, 0x0007050E
    mov ecx, 6
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50001
    mov edi, 0x5A5A0510
    push dword 0x00000897
    popfd
    call f_e2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e97
    call emit_cmp

; case 98: REPE SCASW a16 DF=0 ECX=A5A50005 EDI=5A5A0610, ES 20h, 5, stops at 2
c98:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b98_0
    mov edi, 0x0007060E
    mov ecx, 14
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A0610
    push dword 0x00000897
    popfd
    call f_e2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e98
    call emit_cmp

; case 99: REPE SCASW a16 DF=0 ECX=A5A50007 EDI=5A5A0710, ES 20h, 7, stops at the last
c99:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b99_0
    mov edi, 0x0007070E
    mov ecx, 18
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50007
    mov edi, 0x5A5A0710
    push dword 0x00000897
    popfd
    call f_e2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e99
    call emit_cmp

; case 100: REPE SCASW a16 DF=0 ECX=00010003 EDI=5A5A0810, ES 20h, count above 16 bits
c100:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b100_0
    mov edi, 0x0007080E
    mov ecx, 10
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00010003
    mov edi, 0x5A5A0810
    push dword 0x00000897
    popfd
    call f_e2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e100
    call emit_cmp

; case 101: REPE SCASW a16 DF=0 ECX=A5A50005 EDI=5A5A0911, ES 20h, 5 misaligned, stops at 3
c101:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b101_0
    mov edi, 0x0007090F
    mov ecx, 14
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A0911
    push dword 0x00000897
    popfd
    call f_e2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e101
    call emit_cmp

; case 102: REPE SCASW a16 DF=1 ECX=00010000 EDI=5A5A04E0, ES 20h, count 0
c102:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b102_0
    mov edi, 0x000704E0
    mov ecx, 4
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00010000
    mov edi, 0x5A5A04E0
    push dword 0x00000C97
    popfd
    call f_e2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e102
    call emit_cmp

; case 103: REPE SCASW a16 DF=1 ECX=A5A50001 EDI=5A5A05E0, ES 20h, 1, stops
c103:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b103_0
    mov edi, 0x000705DE
    mov ecx, 6
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50001
    mov edi, 0x5A5A05E0
    push dword 0x00000C97
    popfd
    call f_e2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e103
    call emit_cmp

; case 104: REPE SCASW a16 DF=1 ECX=A5A50005 EDI=5A5A06E0, ES 20h, 5, stops at 2
c104:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b104_0
    mov edi, 0x000706D6
    mov ecx, 14
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A06E0
    push dword 0x00000C97
    popfd
    call f_e2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e104
    call emit_cmp

; case 105: REPE SCASW a16 DF=1 ECX=A5A50007 EDI=5A5A07E0, ES 20h, 7, stops at the last
c105:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b105_0
    mov edi, 0x000707D2
    mov ecx, 18
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50007
    mov edi, 0x5A5A07E0
    push dword 0x00000C97
    popfd
    call f_e2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e105
    call emit_cmp

; case 106: REPE SCASW a16 DF=1 ECX=00010003 EDI=5A5A08E0, ES 20h, count above 16 bits
c106:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b106_0
    mov edi, 0x000708DA
    mov ecx, 10
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00010003
    mov edi, 0x5A5A08E0
    push dword 0x00000C97
    popfd
    call f_e2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e106
    call emit_cmp

; case 107: REPE SCASW a16 DF=1 ECX=A5A50005 EDI=5A5A09E1, ES 20h, 5 misaligned, stops at 3
c107:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b107_0
    mov edi, 0x000709D7
    mov ecx, 14
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A09E1
    push dword 0x00000C97
    popfd
    call f_e2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e107
    call emit_cmp

; case 108: REPE SCASW a32 DF=0 ECX=00000000 EDI=00060010, ES 18h, count 0
c108:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b108_0
    mov edi, 0x0006000E
    mov ecx, 4
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000000
    mov edi, 0x00060010
    push dword 0x00000897
    popfd
    call f_e2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e108
    call emit_cmp

; case 109: REPE SCASW a32 DF=0 ECX=00000001 EDI=00060110, ES 18h, 1, stops
c109:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b109_0
    mov edi, 0x0006010E
    mov ecx, 6
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000001
    mov edi, 0x00060110
    push dword 0x00000897
    popfd
    call f_e2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e109
    call emit_cmp

; case 110: REPE SCASW a32 DF=0 ECX=00000005 EDI=00060210, ES 18h, 5, stops at 2
c110:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b110_0
    mov edi, 0x0006020E
    mov ecx, 14
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000005
    mov edi, 0x00060210
    push dword 0x00000897
    popfd
    call f_e2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e110
    call emit_cmp

; case 111: REPE SCASW a32 DF=0 ECX=00000007 EDI=00060310, ES 18h, 7, stops at the last
c111:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b111_0
    mov edi, 0x0006030E
    mov ecx, 18
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000007
    mov edi, 0x00060310
    push dword 0x00000897
    popfd
    call f_e2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e111
    call emit_cmp

; case 112: REPE SCASW a32 DF=0 ECX=00010000 EDI=00060410, ES 18h, count above 16 bits
c112:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b112_0
    mov edi, 0x0006040E
    mov ecx, 18
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00010000
    mov edi, 0x00060410
    push dword 0x00000897
    popfd
    call f_e2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e112
    call emit_cmp

; case 113: REPE SCASW a32 DF=0 ECX=00000005 EDI=00060511, ES 18h, 5 misaligned, stops at 3
c113:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b113_0
    mov edi, 0x0006050F
    mov ecx, 14
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000005
    mov edi, 0x00060511
    push dword 0x00000897
    popfd
    call f_e2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e113
    call emit_cmp

; case 114: REPE SCASW a32 DF=1 ECX=00000000 EDI=000600E0, ES 18h, count 0
c114:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b114_0
    mov edi, 0x000600E0
    mov ecx, 4
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000000
    mov edi, 0x000600E0
    push dword 0x00000C97
    popfd
    call f_e2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e114
    call emit_cmp

; case 115: REPE SCASW a32 DF=1 ECX=00000001 EDI=000601E0, ES 18h, 1, stops
c115:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b115_0
    mov edi, 0x000601DE
    mov ecx, 6
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000001
    mov edi, 0x000601E0
    push dword 0x00000C97
    popfd
    call f_e2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e115
    call emit_cmp

; case 116: REPE SCASW a32 DF=1 ECX=00000005 EDI=000602E0, ES 18h, 5, stops at 2
c116:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b116_0
    mov edi, 0x000602D6
    mov ecx, 14
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000005
    mov edi, 0x000602E0
    push dword 0x00000C97
    popfd
    call f_e2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e116
    call emit_cmp

; case 117: REPE SCASW a32 DF=1 ECX=00000007 EDI=000603E0, ES 18h, 7, stops at the last
c117:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b117_0
    mov edi, 0x000603D2
    mov ecx, 18
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000007
    mov edi, 0x000603E0
    push dword 0x00000C97
    popfd
    call f_e2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e117
    call emit_cmp

; case 118: REPE SCASW a32 DF=1 ECX=00010000 EDI=000604E0, ES 18h, count above 16 bits
c118:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b118_0
    mov edi, 0x000604D2
    mov ecx, 18
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00010000
    mov edi, 0x000604E0
    push dword 0x00000C97
    popfd
    call f_e2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e118
    call emit_cmp

; case 119: REPE SCASW a32 DF=1 ECX=00000005 EDI=000605E1, ES 18h, 5 misaligned, stops at 3
c119:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b119_0
    mov edi, 0x000605D7
    mov ecx, 14
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000005
    mov edi, 0x000605E1
    push dword 0x00000C97
    popfd
    call f_e2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e119
    call emit_cmp

; case 120: REPE SCASD a16 DF=0 ECX=00010000 EDI=5A5A0410, ES 20h, count 0
c120:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b120_0
    mov edi, 0x0007040C
    mov ecx, 8
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00010000
    mov edi, 0x5A5A0410
    push dword 0x00000897
    popfd
    call f_e4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e120
    call emit_cmp

; case 121: REPE SCASD a16 DF=0 ECX=A5A50001 EDI=5A5A0510, ES 20h, 1, stops
c121:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b121_0
    mov edi, 0x0007050C
    mov ecx, 12
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50001
    mov edi, 0x5A5A0510
    push dword 0x00000897
    popfd
    call f_e4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e121
    call emit_cmp

; case 122: REPE SCASD a16 DF=0 ECX=A5A50005 EDI=5A5A0610, ES 20h, 5, stops at 2
c122:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b122_0
    mov edi, 0x0007060C
    mov ecx, 28
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A0610
    push dword 0x00000897
    popfd
    call f_e4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e122
    call emit_cmp

; case 123: REPE SCASD a16 DF=0 ECX=A5A50007 EDI=5A5A0710, ES 20h, 7, stops at the last
c123:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b123_0
    mov edi, 0x0007070C
    mov ecx, 36
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50007
    mov edi, 0x5A5A0710
    push dword 0x00000897
    popfd
    call f_e4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e123
    call emit_cmp

; case 124: REPE SCASD a16 DF=0 ECX=00010003 EDI=5A5A0810, ES 20h, count above 16 bits
c124:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b124_0
    mov edi, 0x0007080C
    mov ecx, 20
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00010003
    mov edi, 0x5A5A0810
    push dword 0x00000897
    popfd
    call f_e4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e124
    call emit_cmp

; case 125: REPE SCASD a16 DF=0 ECX=A5A50005 EDI=5A5A0911, ES 20h, 5 misaligned, stops at 3
c125:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b125_0
    mov edi, 0x0007090D
    mov ecx, 28
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A0911
    push dword 0x00000897
    popfd
    call f_e4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e125
    call emit_cmp

; case 126: REPE SCASD a16 DF=1 ECX=00010000 EDI=5A5A04E0, ES 20h, count 0
c126:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b126_0
    mov edi, 0x000704E0
    mov ecx, 8
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00010000
    mov edi, 0x5A5A04E0
    push dword 0x00000C97
    popfd
    call f_e4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e126
    call emit_cmp

; case 127: REPE SCASD a16 DF=1 ECX=A5A50001 EDI=5A5A05E0, ES 20h, 1, stops
c127:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b127_0
    mov edi, 0x000705DC
    mov ecx, 12
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50001
    mov edi, 0x5A5A05E0
    push dword 0x00000C97
    popfd
    call f_e4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e127
    call emit_cmp

; case 128: REPE SCASD a16 DF=1 ECX=A5A50005 EDI=5A5A06E0, ES 20h, 5, stops at 2
c128:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b128_0
    mov edi, 0x000706CC
    mov ecx, 28
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A06E0
    push dword 0x00000C97
    popfd
    call f_e4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e128
    call emit_cmp

; case 129: REPE SCASD a16 DF=1 ECX=A5A50007 EDI=5A5A07E0, ES 20h, 7, stops at the last
c129:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b129_0
    mov edi, 0x000707C4
    mov ecx, 36
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50007
    mov edi, 0x5A5A07E0
    push dword 0x00000C97
    popfd
    call f_e4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e129
    call emit_cmp

; case 130: REPE SCASD a16 DF=1 ECX=00010003 EDI=5A5A08E0, ES 20h, count above 16 bits
c130:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b130_0
    mov edi, 0x000708D4
    mov ecx, 20
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00010003
    mov edi, 0x5A5A08E0
    push dword 0x00000C97
    popfd
    call f_e4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e130
    call emit_cmp

; case 131: REPE SCASD a16 DF=1 ECX=A5A50005 EDI=5A5A09E1, ES 20h, 5 misaligned, stops at 3
c131:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b131_0
    mov edi, 0x000709CD
    mov ecx, 28
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A09E1
    push dword 0x00000C97
    popfd
    call f_e4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e131
    call emit_cmp

; case 132: REPE SCASD a32 DF=0 ECX=00000000 EDI=00060010, ES 18h, count 0
c132:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b132_0
    mov edi, 0x0006000C
    mov ecx, 8
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000000
    mov edi, 0x00060010
    push dword 0x00000897
    popfd
    call f_e4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e132
    call emit_cmp

; case 133: REPE SCASD a32 DF=0 ECX=00000001 EDI=00060110, ES 18h, 1, stops
c133:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b133_0
    mov edi, 0x0006010C
    mov ecx, 12
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000001
    mov edi, 0x00060110
    push dword 0x00000897
    popfd
    call f_e4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e133
    call emit_cmp

; case 134: REPE SCASD a32 DF=0 ECX=00000005 EDI=00060210, ES 18h, 5, stops at 2
c134:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b134_0
    mov edi, 0x0006020C
    mov ecx, 28
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000005
    mov edi, 0x00060210
    push dword 0x00000897
    popfd
    call f_e4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e134
    call emit_cmp

; case 135: REPE SCASD a32 DF=0 ECX=00000007 EDI=00060310, ES 18h, 7, stops at the last
c135:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b135_0
    mov edi, 0x0006030C
    mov ecx, 36
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000007
    mov edi, 0x00060310
    push dword 0x00000897
    popfd
    call f_e4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e135
    call emit_cmp

; case 136: REPE SCASD a32 DF=0 ECX=00010000 EDI=00060410, ES 18h, count above 16 bits
c136:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b136_0
    mov edi, 0x0006040C
    mov ecx, 36
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00010000
    mov edi, 0x00060410
    push dword 0x00000897
    popfd
    call f_e4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e136
    call emit_cmp

; case 137: REPE SCASD a32 DF=0 ECX=00000005 EDI=00060511, ES 18h, 5 misaligned, stops at 3
c137:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b137_0
    mov edi, 0x0006050D
    mov ecx, 28
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000005
    mov edi, 0x00060511
    push dword 0x00000897
    popfd
    call f_e4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e137
    call emit_cmp

; case 138: REPE SCASD a32 DF=1 ECX=00000000 EDI=000600E0, ES 18h, count 0
c138:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b138_0
    mov edi, 0x000600E0
    mov ecx, 8
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000000
    mov edi, 0x000600E0
    push dword 0x00000C97
    popfd
    call f_e4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e138
    call emit_cmp

; case 139: REPE SCASD a32 DF=1 ECX=00000001 EDI=000601E0, ES 18h, 1, stops
c139:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b139_0
    mov edi, 0x000601DC
    mov ecx, 12
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000001
    mov edi, 0x000601E0
    push dword 0x00000C97
    popfd
    call f_e4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e139
    call emit_cmp

; case 140: REPE SCASD a32 DF=1 ECX=00000005 EDI=000602E0, ES 18h, 5, stops at 2
c140:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b140_0
    mov edi, 0x000602CC
    mov ecx, 28
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000005
    mov edi, 0x000602E0
    push dword 0x00000C97
    popfd
    call f_e4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e140
    call emit_cmp

; case 141: REPE SCASD a32 DF=1 ECX=00000007 EDI=000603E0, ES 18h, 7, stops at the last
c141:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b141_0
    mov edi, 0x000603C4
    mov ecx, 36
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000007
    mov edi, 0x000603E0
    push dword 0x00000C97
    popfd
    call f_e4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e141
    call emit_cmp

; case 142: REPE SCASD a32 DF=1 ECX=00010000 EDI=000604E0, ES 18h, count above 16 bits
c142:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b142_0
    mov edi, 0x000604C4
    mov ecx, 36
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00010000
    mov edi, 0x000604E0
    push dword 0x00000C97
    popfd
    call f_e4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e142
    call emit_cmp

; case 143: REPE SCASD a32 DF=1 ECX=00000005 EDI=000605E1, ES 18h, 5 misaligned, stops at 3
c143:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b143_0
    mov edi, 0x000605CD
    mov ecx, 28
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0x00000005
    mov edi, 0x000605E1
    push dword 0x00000C97
    popfd
    call f_e4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e143
    call emit_cmp

; case 144: REPNE SCASB a16 DF=0 ECX=A5A50008 EDI=5A5AFFFC, ES 20h, DI wraps in a 64 KB segment
c144:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b144_0
    mov edi, 0x00070000
    mov ecx, 5
    rep movsb
    mov esi, b144_1
    mov edi, 0x0007FFFB
    mov ecx, 5
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50008
    mov edi, 0x5A5AFFFC
    push dword 0x00000897
    popfd
    call f_ne1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e144
    call emit_cmp

; case 145: REPNE SCASB a16 DF=1 ECX=A5A50008 EDI=5A5A0003, ES 20h, DI wraps in a 64 KB segment
c145:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b145_0
    mov edi, 0x00070000
    mov ecx, 5
    rep movsb
    mov esi, b145_1
    mov edi, 0x0007FFFB
    mov ecx, 5
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50008
    mov edi, 0x5A5A0003
    push dword 0x00000C97
    popfd
    call f_ne1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e145
    call emit_cmp

; case 146: REPNE SCASW a16 DF=0 ECX=A5A50005 EDI=5A5AFFFA, ES 20h, DI wraps in a 64 KB segment
c146:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b146_0
    mov edi, 0x00070000
    mov ecx, 6
    rep movsb
    mov esi, b146_1
    mov edi, 0x0007FFF8
    mov ecx, 8
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5AFFFA
    push dword 0x00000897
    popfd
    call f_ne2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e146
    call emit_cmp

; case 147: REPNE SCASW a16 DF=1 ECX=A5A50005 EDI=5A5A0004, ES 20h, DI wraps in a 64 KB segment
c147:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b147_0
    mov edi, 0x00070000
    mov ecx, 8
    rep movsb
    mov esi, b147_1
    mov edi, 0x0007FFFA
    mov ecx, 6
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A0004
    push dword 0x00000C97
    popfd
    call f_ne2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e147
    call emit_cmp

; case 148: REPNE SCASD a16 DF=0 ECX=A5A50004 EDI=5A5AFFF8, ES 20h, DI wraps in a 64 KB segment
c148:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b148_0
    mov edi, 0x00070000
    mov ecx, 12
    rep movsb
    mov esi, b148_1
    mov edi, 0x0007FFF4
    mov ecx, 12
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50004
    mov edi, 0x5A5AFFF8
    push dword 0x00000897
    popfd
    call f_ne4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e148
    call emit_cmp

; case 149: REPNE SCASD a16 DF=1 ECX=A5A50004 EDI=5A5A0004, ES 20h, DI wraps in a 64 KB segment
c149:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b149_0
    mov edi, 0x00070000
    mov ecx, 12
    rep movsb
    mov esi, b149_1
    mov edi, 0x0007FFF4
    mov ecx, 12
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50004
    mov edi, 0x5A5A0004
    push dword 0x00000C97
    popfd
    call f_ne4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e149
    call emit_cmp

; case 150: REPE SCASB a16 DF=0 ECX=A5A50008 EDI=5A5AFFFC, ES 20h, DI wraps in a 64 KB segment
c150:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b150_0
    mov edi, 0x00070000
    mov ecx, 5
    rep movsb
    mov esi, b150_1
    mov edi, 0x0007FFFB
    mov ecx, 5
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50008
    mov edi, 0x5A5AFFFC
    push dword 0x00000897
    popfd
    call f_e1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e150
    call emit_cmp

; case 151: REPE SCASB a16 DF=1 ECX=A5A50008 EDI=5A5A0003, ES 20h, DI wraps in a 64 KB segment
c151:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b151_0
    mov edi, 0x00070000
    mov ecx, 5
    rep movsb
    mov esi, b151_1
    mov edi, 0x0007FFFB
    mov ecx, 5
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50008
    mov edi, 0x5A5A0003
    push dword 0x00000C97
    popfd
    call f_e1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e151
    call emit_cmp

; case 152: REPE SCASW a16 DF=0 ECX=A5A50005 EDI=5A5AFFFA, ES 20h, DI wraps in a 64 KB segment
c152:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b152_0
    mov edi, 0x00070000
    mov ecx, 6
    rep movsb
    mov esi, b152_1
    mov edi, 0x0007FFF8
    mov ecx, 8
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5AFFFA
    push dword 0x00000897
    popfd
    call f_e2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e152
    call emit_cmp

; case 153: REPE SCASW a16 DF=1 ECX=A5A50005 EDI=5A5A0004, ES 20h, DI wraps in a 64 KB segment
c153:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b153_0
    mov edi, 0x00070000
    mov ecx, 8
    rep movsb
    mov esi, b153_1
    mov edi, 0x0007FFFA
    mov ecx, 6
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A0004
    push dword 0x00000C97
    popfd
    call f_e2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e153
    call emit_cmp

; case 154: REPE SCASD a16 DF=0 ECX=A5A50004 EDI=5A5AFFF8, ES 20h, DI wraps in a 64 KB segment
c154:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b154_0
    mov edi, 0x00070000
    mov ecx, 12
    rep movsb
    mov esi, b154_1
    mov edi, 0x0007FFF4
    mov ecx, 12
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50004
    mov edi, 0x5A5AFFF8
    push dword 0x00000897
    popfd
    call f_e4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e154
    call emit_cmp

; case 155: REPE SCASD a16 DF=1 ECX=A5A50004 EDI=5A5A0004, ES 20h, DI wraps in a 64 KB segment
c155:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b155_0
    mov edi, 0x00070000
    mov ecx, 12
    rep movsb
    mov esi, b155_1
    mov edi, 0x0007FFF4
    mov ecx, 12
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50004
    mov edi, 0x5A5A0004
    push dword 0x00000C97
    popfd
    call f_e4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e155
    call emit_cmp

; case 156: REPE SCASD a32 DF=0 ECX=00000008 EDI=00000FF0, ES 28h, limit 0FFFh, element 4
c156:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b156_0
    mov edi, 0x00062FEC
    mov ecx, 20
    rep movsb
    mov ax, 0x28
    mov es, ax
    mov dword [gp_resume], f_e4_a32_e
    mov dword [gp_count], 0
    mov eax, 0x11223C5A
    mov ecx, 0x00000008
    mov edi, 0x00000FF0
    push dword 0x00000897
    popfd
    call f_e4_a32
    mov ebp, 0x0D
    mov ecx, [gp_ecx]
    mov edi, [gp_edi]
    mov ebx, [gp_flags]
    and ebx, 0x8D5
    mov esi, e156
    call emit_cmp
    mov ebp, [gp_count]
    mov ecx, [gp_eip]
    mov edi, [gp_err]
    xor ebx, ebx
    mov esi, e156_h
    call emit_cmp

; case 157: REPNE SCASW a32 DF=0 ECX=00000003 EDI=00000FFD, ES 28h, limit 0FFFh, misaligned element 1
c157:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b157_0
    mov edi, 0x00062FFB
    mov ecx, 4
    rep movsb
    mov ax, 0x28
    mov es, ax
    mov dword [gp_resume], f_ne2_a32_e
    mov dword [gp_count], 0
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000003
    mov edi, 0x00000FFD
    push dword 0x00000897
    popfd
    call f_ne2_a32
    mov ebp, 0x0D
    mov ecx, [gp_ecx]
    mov edi, [gp_edi]
    mov ebx, [gp_flags]
    and ebx, 0x8D5
    mov esi, e157
    call emit_cmp
    mov ebp, [gp_count]
    mov ecx, [gp_eip]
    mov edi, [gp_err]
    xor ebx, ebx
    mov esi, e157_h
    call emit_cmp

; case 158: REPE SCASW a16 DF=0 ECX=A5A50003 EDI=5A5AFFFD, ES 20h, a16, a word at FFFF, limit FFFFh
c158:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b158_0
    mov edi, 0x00070001
    mov ecx, 4
    rep movsb
    mov esi, b158_1
    mov edi, 0x0007FFFB
    mov ecx, 4
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov dword [gp_resume], f_e2_a16_e
    mov dword [gp_count], 0
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50003
    mov edi, 0x5A5AFFFD
    push dword 0x00000897
    popfd
    call f_e2_a16
    mov ebp, 0x0D
    mov ecx, [gp_ecx]
    mov edi, [gp_edi]
    mov ebx, [gp_flags]
    and ebx, 0x8D5
    mov esi, e158
    call emit_cmp
    mov ebp, [gp_count]
    mov ecx, [gp_eip]
    mov edi, [gp_err]
    xor ebx, ebx
    mov esi, e158_h
    call emit_cmp

; case 159: REPNE SCASB a32 DF=0 ECX=00000000 EDI=00000100, ES 00h, null ES, ECX = 0: no access
c159:
    mov ax, 0x18
    mov es, ax
    cld
    mov ax, 0x00
    mov es, ax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000000
    mov edi, 0x00000100
    push dword 0x00000897
    popfd
    call f_ne1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e159
    call emit_cmp

; case 160: REPNE SCASB a32 DF=0 ECX=00000002 EDI=00000100, ES 00h, null ES, ECX = 2
c160:
    mov ax, 0x18
    mov es, ax
    cld
    mov ax, 0x00
    mov es, ax
    mov dword [gp_resume], f_ne1_a32_e
    mov dword [gp_count], 0
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000002
    mov edi, 0x00000100
    push dword 0x00000897
    popfd
    call f_ne1_a32
    mov ebp, 0x0D
    mov ecx, [gp_ecx]
    mov edi, [gp_edi]
    mov ebx, [gp_flags]
    and ebx, 0x8D5
    mov esi, e160
    call emit_cmp
    mov ebp, [gp_count]
    mov ecx, [gp_eip]
    mov edi, [gp_err]
    xor ebx, ebx
    mov esi, e160_h
    call emit_cmp

; case 161: REPE SCASB a32 DF=1 ECX=00000006 EDI=00000003, ES 28h, DF=1, EDI 0 -> FFFFFFFF, element 4
c161:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b161_0
    mov edi, 0x00062000
    mov ecx, 5
    rep movsb
    mov ax, 0x28
    mov es, ax
    mov dword [gp_resume], f_e1_a32_e
    mov dword [gp_count], 0
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000006
    mov edi, 0x00000003
    push dword 0x00000C97
    popfd
    call f_e1_a32
    mov ebp, 0x0D
    mov ecx, [gp_ecx]
    mov edi, [gp_edi]
    mov ebx, [gp_flags]
    and ebx, 0x8D5
    mov esi, e161
    call emit_cmp
    mov ebp, [gp_count]
    mov ecx, [gp_eip]
    mov edi, [gp_err]
    xor ebx, ebx
    mov esi, e161_h
    call emit_cmp

; case 162: REPNE SCASB a32 DF=0 ECX=00000014 EDI=00061000, ES 18h, data breakpoint DR0: byte, element 9
c162:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b162_0
    mov edi, 0x00060FFF
    mov ecx, 22
    rep movsb
    mov ax, 0x18
    mov es, ax
    xor eax, eax
    mov dr0, eax
    mov dr1, eax
    mov dr2, eax
    mov dr3, eax
    mov dr6, eax
    mov dword [db_count], 0
    mov eax, 0x00061009
    mov dr0, eax
    mov eax, 0x00030001
    mov dr7, eax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000014
    mov edi, 0x00061000
    push dword 0x00000897
    popfd
    call f_ne1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    xor eax, eax
    mov dr7, eax
    mov ebp, 1
    mov ecx, [db_ecx]
    mov edi, [db_edi]
    mov ebx, [db_dr6]
    and ebx, 0x0F
    mov esi, e162_d
    call emit_cmp
    mov ebp, [db_count]
    mov ecx, [db_eip]
    mov edi, [db_flags]
    and edi, 0x8D5
    mov ebx, [db_flags]
    and ebx, 0x10000
    mov esi, e162_t
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e162
    call emit_cmp

; case 163: REPE SCASW a32 DF=1 ECX=0000000C EDI=00061120, ES 18h, data breakpoint DR1: dword range, DF=1, element 7
c163:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b163_0
    mov edi, 0x00061108
    mov ecx, 28
    rep movsb
    mov ax, 0x18
    mov es, ax
    xor eax, eax
    mov dr0, eax
    mov dr1, eax
    mov dr2, eax
    mov dr3, eax
    mov dr6, eax
    mov dword [db_count], 0
    mov eax, 0x00061110
    mov dr1, eax
    mov eax, 0x00F00004
    mov dr7, eax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x0000000C
    mov edi, 0x00061120
    push dword 0x00000C97
    popfd
    call f_e2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    xor eax, eax
    mov dr7, eax
    mov ebp, 1
    mov ecx, [db_ecx]
    mov edi, [db_edi]
    mov ebx, [db_dr6]
    and ebx, 0x0F
    mov esi, e163_d
    call emit_cmp
    mov ebp, [db_count]
    mov ecx, [db_eip]
    mov edi, [db_flags]
    and edi, 0x8D5
    mov ebx, [db_flags]
    and ebx, 0x10000
    mov esi, e163_t
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e163
    call emit_cmp

; case 164: REPNE SCASD a32 DF=0 ECX=00000006 EDI=00061200, ES 18h, data breakpoint DR2: the last element
c164:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b164_0
    mov edi, 0x000611FC
    mov ecx, 32
    rep movsb
    mov ax, 0x18
    mov es, ax
    xor eax, eax
    mov dr0, eax
    mov dr1, eax
    mov dr2, eax
    mov dr3, eax
    mov dr6, eax
    mov dword [db_count], 0
    mov eax, 0x00061214
    mov dr2, eax
    mov eax, 0x0F000010
    mov dr7, eax
    mov eax, 0x11223C5A
    mov ecx, 0x00000006
    mov edi, 0x00061200
    push dword 0x00000897
    popfd
    call f_ne4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    xor eax, eax
    mov dr7, eax
    mov ebp, 1
    mov ecx, [db_ecx]
    mov edi, [db_edi]
    mov ebx, [db_dr6]
    and ebx, 0x0F
    mov esi, e164_d
    call emit_cmp
    mov ebp, [db_count]
    mov ecx, [db_eip]
    mov edi, [db_flags]
    and edi, 0x8D5
    mov ebx, [db_flags]
    and ebx, 0x10000
    mov esi, e164_t
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e164
    call emit_cmp

; case 165: REPNE SCASB a32 DF=0 ECX=0000000A EDI=00061300, ES 18h, data breakpoint DR3: the stopping element
c165:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b165_0
    mov edi, 0x000612FF
    mov ecx, 12
    rep movsb
    mov ax, 0x18
    mov es, ax
    xor eax, eax
    mov dr0, eax
    mov dr1, eax
    mov dr2, eax
    mov dr3, eax
    mov dr6, eax
    mov dword [db_count], 0
    mov eax, 0x00061304
    mov dr3, eax
    mov eax, 0x30000040
    mov dr7, eax
    mov eax, 0x7E7E7E5A
    mov ecx, 0x0000000A
    mov edi, 0x00061300
    push dword 0x00000897
    popfd
    call f_ne1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    xor eax, eax
    mov dr7, eax
    mov ebp, 1
    mov ecx, [db_ecx]
    mov edi, [db_edi]
    mov ebx, [db_dr6]
    and ebx, 0x0F
    mov esi, e165_d
    call emit_cmp
    mov ebp, [db_count]
    mov ecx, [db_eip]
    mov edi, [db_flags]
    and edi, 0x8D5
    mov ebx, [db_flags]
    and ebx, 0x10000
    mov esi, e165_t
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e165
    call emit_cmp

; case 166: REPE SCASB a16 DF=0 ECX=A5A50008 EDI=5A5A0100, ES 20h, data breakpoint DR0: a16, element 3
c166:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b166_0
    mov edi, 0x000700FF
    mov ecx, 10
    rep movsb
    mov ax, 0x20
    mov es, ax
    xor eax, eax
    mov dr0, eax
    mov dr1, eax
    mov dr2, eax
    mov dr3, eax
    mov dr6, eax
    mov dword [db_count], 0
    mov eax, 0x00070103
    mov dr0, eax
    mov eax, 0x00030001
    mov dr7, eax
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A50008
    mov edi, 0x5A5A0100
    push dword 0x00000897
    popfd
    call f_e1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    xor eax, eax
    mov dr7, eax
    mov ebp, 1
    mov ecx, [db_ecx]
    mov edi, [db_edi]
    mov ebx, [db_dr6]
    and ebx, 0x0F
    mov esi, e166_d
    call emit_cmp
    mov ebp, [db_count]
    mov ecx, [db_eip]
    mov edi, [db_flags]
    and edi, 0x8D5
    mov ebx, [db_flags]
    and ebx, 0x10000
    mov esi, e166_t
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e166
    call emit_cmp

; case 167: REPE SCASW a32 DF=0 ECX=00000006 EDI=00061401, ES 18h, data breakpoint DR1: word range, misaligned words, element 4
c167:
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b167_0
    mov edi, 0x000613FF
    mov ecx, 16
    rep movsb
    mov ax, 0x18
    mov es, ax
    xor eax, eax
    mov dr0, eax
    mov dr1, eax
    mov dr2, eax
    mov dr3, eax
    mov dr6, eax
    mov dword [db_count], 0
    mov eax, 0x0006140A
    mov dr1, eax
    mov eax, 0x00700004
    mov dr7, eax
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000006
    mov edi, 0x00061401
    push dword 0x00000897
    popfd
    call f_e2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    xor eax, eax
    mov dr7, eax
    mov ebp, 1
    mov ecx, [db_ecx]
    mov edi, [db_edi]
    mov ebx, [db_dr6]
    and ebx, 0x0F
    mov esi, e167_d
    call emit_cmp
    mov ebp, [db_count]
    mov ecx, [db_eip]
    mov edi, [db_flags]
    and edi, 0x8D5
    mov ebx, [db_flags]
    and ebx, 0x10000
    mov esi, e167_t
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e167
    call emit_cmp
    jmp finish

; emit_cmp: EBP, ECX, EDI, EBX to port E4; each compared with the record at ESI (four dwords and
; a word whose bits 0-3 say which words are compared); a difference counts in [mism].
emit_cmp:
    push eax
    push edx
    mov dx, DATA_PORT
    mov eax, ebp
    out dx, eax
    test byte [esi+16], 1
    jz .w1
    cmp eax, [esi]
    je .w1
    inc dword [mism]
.w1:
    mov eax, ecx
    out dx, eax
    test byte [esi+16], 2
    jz .w2
    cmp eax, [esi+4]
    je .w2
    inc dword [mism]
.w2:
    mov eax, edi
    out dx, eax
    test byte [esi+16], 4
    jz .w3
    cmp eax, [esi+8]
    je .w3
    inc dword [mism]
.w3:
    mov eax, ebx
    out dx, eax
    test byte [esi+16], 8
    jz .w4
    cmp eax, [esi+12]
    je .w4
    inc dword [mism]
.w4:
    pop edx
    pop eax
    ret


; the end: {FFFF, mismatches, 0, 0}, then the status
finish:
    cli
    mov ebp, 0xFFFF
    mov ecx, [mism]
    xor edi, edi
    xor ebx, ebx
    mov esi, e_end
    call emit_cmp
    cmp dword [mism], 0
    jne .bad
    mov al, 0x01
    out STATUS_PORT, al
    hlt
.bad:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

; an unexpected exception or interrupt: DEAD00vv to port E4, then FF
unexp:
    mov dx, DATA_PORT
    or eax, 0xDEAD0000
    out dx, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt


; #GP (vector 13, error code): log ECX, EDI, the error code, the frame's EIP and EFLAGS;
; resume at [gp_resume] (the RET after the instruction)
gp_handler:
    mov [gp_ecx], ecx
    mov [gp_edi], edi
    push eax
    mov eax, [esp+4]
    mov [gp_err], eax
    mov eax, [esp+8]
    mov [gp_eip], eax
    mov eax, [esp+16]
    mov [gp_flags], eax
    mov eax, [gp_resume]
    mov [esp+8], eax
    inc dword [gp_count]
    pop eax
    add esp, 4
    iretd

; #DB (vector 1): log ECX, EDI, DR6, the frame's EIP and EFLAGS; clear DR6, disarm DR7, resume
db_handler:
    mov [db_ecx], ecx
    mov [db_edi], edi
    push eax
    mov eax, dr6
    mov [db_dr6], eax
    mov eax, [esp+4]
    mov [db_eip], eax
    mov eax, [esp+12]
    mov [db_flags], eax
    inc dword [db_count]
    xor eax, eax
    mov dr6, eax
    mov dr7, eax
    pop eax
    iretd

ex_00:
    mov eax, 0x00
    jmp unexp
ex_02:
    mov eax, 0x02
    jmp unexp
ex_03:
    mov eax, 0x03
    jmp unexp
ex_04:
    mov eax, 0x04
    jmp unexp
ex_05:
    mov eax, 0x05
    jmp unexp
ex_06:
    mov eax, 0x06
    jmp unexp
ex_07:
    mov eax, 0x07
    jmp unexp
ex_08:
    mov eax, 0x08
    jmp unexp
ex_09:
    mov eax, 0x09
    jmp unexp
ex_0a:
    mov eax, 0x0A
    jmp unexp
ex_0b:
    mov eax, 0x0B
    jmp unexp
ex_0c:
    mov eax, 0x0C
    jmp unexp
ex_0e:
    mov eax, 0x0E
    jmp unexp
ex_0f:
    mov eax, 0x0F
    jmp unexp
ex_10:
    mov eax, 0x10
    jmp unexp
ex_11:
    mov eax, 0x11
    jmp unexp
ex_12:
    mov eax, 0x12
    jmp unexp
ex_13:
    mov eax, 0x13
    jmp unexp
ex_14:
    mov eax, 0x14
    jmp unexp
ex_15:
    mov eax, 0x15
    jmp unexp
ex_16:
    mov eax, 0x16
    jmp unexp
ex_17:
    mov eax, 0x17
    jmp unexp
ex_18:
    mov eax, 0x18
    jmp unexp
ex_19:
    mov eax, 0x19
    jmp unexp
ex_1a:
    mov eax, 0x1A
    jmp unexp
ex_1b:
    mov eax, 0x1B
    jmp unexp
ex_1c:
    mov eax, 0x1C
    jmp unexp
ex_1d:
    mov eax, 0x1D
    jmp unexp
ex_1e:
    mov eax, 0x1E
    jmp unexp
ex_1f:
    mov eax, 0x1F
    jmp unexp

b0_0:
    db 0x5A, 0x5A
e0: dd 0x00000000, 0x00010000, 0x5A5A0410, 0x00000895
    dw 0xF
b1_0:
    db 0x5A, 0x5A, 0x5A
e1: dd 0x00000000, 0xA5A50000, 0x5A5A0511, 0x00000044
    dw 0xF
b2_0:
    db 0x5A, 0xDA, 0xDA, 0x5A, 0xDA, 0xDA, 0x5A
e2: dd 0x00000000, 0xA5A50002, 0x5A5A0613, 0x00000044
    dw 0xF
b3_0:
    db 0x5A, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0x5A, 0x5A
e3: dd 0x00000000, 0xA5A50000, 0x5A5A0717, 0x00000044
    dw 0xF
b4_0:
    db 0x5A, 0xDA, 0xDA, 0xDA, 0x5A
e4: dd 0x00000000, 0x00010000, 0x5A5A0813, 0x00000881
    dw 0xF
b5_0:
    db 0x5A, 0xDA, 0xDA, 0xDA, 0x5A, 0xDA, 0x5A
e5: dd 0x00000000, 0xA5A50001, 0x5A5A0915, 0x00000044
    dw 0xF
b6_0:
    db 0x5A, 0x5A
e6: dd 0x00000000, 0x00010000, 0x5A5A04E0, 0x00000895
    dw 0xF
b7_0:
    db 0x5A, 0x5A, 0x5A
e7: dd 0x00000000, 0xA5A50000, 0x5A5A05DF, 0x00000044
    dw 0xF
b8_0:
    db 0x5A, 0xDA, 0xDA, 0x5A, 0xDA, 0xDA, 0x5A
e8: dd 0x00000000, 0xA5A50002, 0x5A5A06DD, 0x00000044
    dw 0xF
b9_0:
    db 0x5A, 0x5A, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0x5A
e9: dd 0x00000000, 0xA5A50000, 0x5A5A07D9, 0x00000044
    dw 0xF
b10_0:
    db 0x5A, 0xDA, 0xDA, 0xDA, 0x5A
e10: dd 0x00000000, 0x00010000, 0x5A5A08DD, 0x00000881
    dw 0xF
b11_0:
    db 0x5A, 0xDA, 0x5A, 0xDA, 0xDA, 0xDA, 0x5A
e11: dd 0x00000000, 0xA5A50001, 0x5A5A09DD, 0x00000044
    dw 0xF
b12_0:
    db 0x5A, 0x5A
e12: dd 0x00000000, 0x00000000, 0x00060010, 0x00000895
    dw 0xF
b13_0:
    db 0x5A, 0x5A, 0x5A
e13: dd 0x00000000, 0x00000000, 0x00060111, 0x00000044
    dw 0xF
b14_0:
    db 0x5A, 0xDA, 0xDA, 0x5A, 0xDA, 0xDA, 0x5A
e14: dd 0x00000000, 0x00000002, 0x00060213, 0x00000044
    dw 0xF
b15_0:
    db 0x5A, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0x5A, 0x5A
e15: dd 0x00000000, 0x00000000, 0x00060317, 0x00000044
    dw 0xF
b16_0:
    db 0x5A, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0x5A, 0xDA, 0x5A
e16: dd 0x00000000, 0x0000FFFA, 0x00060416, 0x00000044
    dw 0xF
b17_0:
    db 0x5A, 0xDA, 0xDA, 0xDA, 0x5A, 0xDA, 0x5A
e17: dd 0x00000000, 0x00000001, 0x00060515, 0x00000044
    dw 0xF
b18_0:
    db 0x5A, 0x5A
e18: dd 0x00000000, 0x00000000, 0x000600E0, 0x00000895
    dw 0xF
b19_0:
    db 0x5A, 0x5A, 0x5A
e19: dd 0x00000000, 0x00000000, 0x000601DF, 0x00000044
    dw 0xF
b20_0:
    db 0x5A, 0xDA, 0xDA, 0x5A, 0xDA, 0xDA, 0x5A
e20: dd 0x00000000, 0x00000002, 0x000602DD, 0x00000044
    dw 0xF
b21_0:
    db 0x5A, 0x5A, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0x5A
e21: dd 0x00000000, 0x00000000, 0x000603D9, 0x00000044
    dw 0xF
b22_0:
    db 0x5A, 0xDA, 0x5A, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0x5A
e22: dd 0x00000000, 0x0000FFFA, 0x000604DA, 0x00000044
    dw 0xF
b23_0:
    db 0x5A, 0xDA, 0x5A, 0xDA, 0xDA, 0xDA, 0x5A
e23: dd 0x00000000, 0x00000001, 0x000605DD, 0x00000044
    dw 0xF
b24_0:
    db 0x5A, 0x3C, 0x5A, 0x3C
e24: dd 0x00000000, 0x00010000, 0x5A5A0410, 0x00000895
    dw 0xF
b25_0:
    db 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C
e25: dd 0x00000000, 0xA5A50000, 0x5A5A0512, 0x00000044
    dw 0xF
b26_0:
    db 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C
e26: dd 0x00000000, 0xA5A50002, 0x5A5A0616, 0x00000044
    dw 0xF
b27_0:
    db 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C
    db 0x5A, 0x3C
e27: dd 0x00000000, 0xA5A50000, 0x5A5A071E, 0x00000044
    dw 0xF
b28_0:
    db 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C
e28: dd 0x00000000, 0x00010000, 0x5A5A0816, 0x00000885
    dw 0xF
b29_0:
    db 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0x3C
e29: dd 0x00000000, 0xA5A50001, 0x5A5A0919, 0x00000044
    dw 0xF
b30_0:
    db 0x5A, 0x3C, 0x5A, 0x3C
e30: dd 0x00000000, 0x00010000, 0x5A5A04E0, 0x00000895
    dw 0xF
b31_0:
    db 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C
e31: dd 0x00000000, 0xA5A50000, 0x5A5A05DE, 0x00000044
    dw 0xF
b32_0:
    db 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C
e32: dd 0x00000000, 0xA5A50002, 0x5A5A06DA, 0x00000044
    dw 0xF
b33_0:
    db 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC
    db 0x5A, 0x3C
e33: dd 0x00000000, 0xA5A50000, 0x5A5A07D2, 0x00000044
    dw 0xF
b34_0:
    db 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C
e34: dd 0x00000000, 0x00010000, 0x5A5A08DA, 0x00000885
    dw 0xF
b35_0:
    db 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C
e35: dd 0x00000000, 0xA5A50001, 0x5A5A09D9, 0x00000044
    dw 0xF
b36_0:
    db 0x5A, 0x3C, 0x5A, 0x3C
e36: dd 0x00000000, 0x00000000, 0x00060010, 0x00000895
    dw 0xF
b37_0:
    db 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C
e37: dd 0x00000000, 0x00000000, 0x00060112, 0x00000044
    dw 0xF
b38_0:
    db 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C
e38: dd 0x00000000, 0x00000002, 0x00060216, 0x00000044
    dw 0xF
b39_0:
    db 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C
    db 0x5A, 0x3C
e39: dd 0x00000000, 0x00000000, 0x0006031E, 0x00000044
    dw 0xF
b40_0:
    db 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C, 0x5A, 0xBC
    db 0x5A, 0x3C
e40: dd 0x00000000, 0x0000FFFA, 0x0006041C, 0x00000044
    dw 0xF
b41_0:
    db 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0x3C
e41: dd 0x00000000, 0x00000001, 0x00060519, 0x00000044
    dw 0xF
b42_0:
    db 0x5A, 0x3C, 0x5A, 0x3C
e42: dd 0x00000000, 0x00000000, 0x000600E0, 0x00000895
    dw 0xF
b43_0:
    db 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C
e43: dd 0x00000000, 0x00000000, 0x000601DE, 0x00000044
    dw 0xF
b44_0:
    db 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C
e44: dd 0x00000000, 0x00000002, 0x000602DA, 0x00000044
    dw 0xF
b45_0:
    db 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC
    db 0x5A, 0x3C
e45: dd 0x00000000, 0x00000000, 0x000603D2, 0x00000044
    dw 0xF
b46_0:
    db 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC
    db 0x5A, 0x3C
e46: dd 0x00000000, 0x0000FFFA, 0x000604D4, 0x00000044
    dw 0xF
b47_0:
    db 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C
e47: dd 0x00000000, 0x00000001, 0x000605D9, 0x00000044
    dw 0xF
b48_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
e48: dd 0x00000000, 0x00010000, 0x5A5A0410, 0x00000895
    dw 0xF
b49_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
e49: dd 0x00000000, 0xA5A50000, 0x5A5A0514, 0x00000044
    dw 0xF
b50_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
e50: dd 0x00000000, 0xA5A50002, 0x5A5A061C, 0x00000044
    dw 0xF
b51_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91
    db 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x11
e51: dd 0x00000000, 0xA5A50000, 0x5A5A072C, 0x00000044
    dw 0xF
b52_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91
    db 0x5A, 0x3C, 0x22, 0x11
e52: dd 0x00000000, 0x00010000, 0x5A5A081C, 0x00000885
    dw 0xF
b53_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
e53: dd 0x00000000, 0xA5A50001, 0x5A5A0921, 0x00000044
    dw 0xF
b54_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
e54: dd 0x00000000, 0x00010000, 0x5A5A04E0, 0x00000895
    dw 0xF
b55_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
e55: dd 0x00000000, 0xA5A50000, 0x5A5A05DC, 0x00000044
    dw 0xF
b56_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
e56: dd 0x00000000, 0xA5A50002, 0x5A5A06D4, 0x00000044
    dw 0xF
b57_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91
    db 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91
    db 0x5A, 0x3C, 0x22, 0x11
e57: dd 0x00000000, 0xA5A50000, 0x5A5A07C4, 0x00000044
    dw 0xF
b58_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91
    db 0x5A, 0x3C, 0x22, 0x11
e58: dd 0x00000000, 0x00010000, 0x5A5A08D4, 0x00000885
    dw 0xF
b59_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91
    db 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
e59: dd 0x00000000, 0xA5A50001, 0x5A5A09D1, 0x00000044
    dw 0xF
b60_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
e60: dd 0x00000000, 0x00000000, 0x00060010, 0x00000895
    dw 0xF
b61_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
e61: dd 0x00000000, 0x00000000, 0x00060114, 0x00000044
    dw 0xF
b62_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
e62: dd 0x00000000, 0x00000002, 0x0006021C, 0x00000044
    dw 0xF
b63_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91
    db 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x11
e63: dd 0x00000000, 0x00000000, 0x0006032C, 0x00000044
    dw 0xF
b64_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91
    db 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91
    db 0x5A, 0x3C, 0x22, 0x11
e64: dd 0x00000000, 0x0000FFFA, 0x00060428, 0x00000044
    dw 0xF
b65_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
e65: dd 0x00000000, 0x00000001, 0x00060521, 0x00000044
    dw 0xF
b66_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
e66: dd 0x00000000, 0x00000000, 0x000600E0, 0x00000895
    dw 0xF
b67_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
e67: dd 0x00000000, 0x00000000, 0x000601DC, 0x00000044
    dw 0xF
b68_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
e68: dd 0x00000000, 0x00000002, 0x000602D4, 0x00000044
    dw 0xF
b69_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91
    db 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91
    db 0x5A, 0x3C, 0x22, 0x11
e69: dd 0x00000000, 0x00000000, 0x000603C4, 0x00000044
    dw 0xF
b70_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91
    db 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91
    db 0x5A, 0x3C, 0x22, 0x11
e70: dd 0x00000000, 0x0000FFFA, 0x000604C8, 0x00000044
    dw 0xF
b71_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91
    db 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
e71: dd 0x00000000, 0x00000001, 0x000605D1, 0x00000044
    dw 0xF
b72_0:
    db 0x5B, 0x5B
e72: dd 0x00000000, 0x00010000, 0x5A5A0410, 0x00000895
    dw 0xF
b73_0:
    db 0x5B, 0x5B, 0x5B
e73: dd 0x00000000, 0xA5A50000, 0x5A5A0511, 0x00000095
    dw 0xF
b74_0:
    db 0x5B, 0x5A, 0x5A, 0x5B, 0x5A, 0x5A, 0x5B
e74: dd 0x00000000, 0xA5A50002, 0x5A5A0613, 0x00000095
    dw 0xF
b75_0:
    db 0x5B, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5B, 0x5B
e75: dd 0x00000000, 0xA5A50000, 0x5A5A0717, 0x00000095
    dw 0xF
b76_0:
    db 0x5B, 0x5A, 0x5A, 0x5A, 0x5B
e76: dd 0x00000000, 0x00010000, 0x5A5A0813, 0x00000044
    dw 0xF
b77_0:
    db 0x5B, 0x5A, 0x5A, 0x5A, 0x5B, 0x5A, 0x5B
e77: dd 0x00000000, 0xA5A50001, 0x5A5A0915, 0x00000095
    dw 0xF
b78_0:
    db 0x5B, 0x5B
e78: dd 0x00000000, 0x00010000, 0x5A5A04E0, 0x00000895
    dw 0xF
b79_0:
    db 0x5B, 0x5B, 0x5B
e79: dd 0x00000000, 0xA5A50000, 0x5A5A05DF, 0x00000095
    dw 0xF
b80_0:
    db 0x5B, 0x5A, 0x5A, 0x5B, 0x5A, 0x5A, 0x5B
e80: dd 0x00000000, 0xA5A50002, 0x5A5A06DD, 0x00000095
    dw 0xF
b81_0:
    db 0x5B, 0x5B, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5B
e81: dd 0x00000000, 0xA5A50000, 0x5A5A07D9, 0x00000095
    dw 0xF
b82_0:
    db 0x5B, 0x5A, 0x5A, 0x5A, 0x5B
e82: dd 0x00000000, 0x00010000, 0x5A5A08DD, 0x00000044
    dw 0xF
b83_0:
    db 0x5B, 0x5A, 0x5B, 0x5A, 0x5A, 0x5A, 0x5B
e83: dd 0x00000000, 0xA5A50001, 0x5A5A09DD, 0x00000095
    dw 0xF
b84_0:
    db 0x5B, 0x5B
e84: dd 0x00000000, 0x00000000, 0x00060010, 0x00000895
    dw 0xF
b85_0:
    db 0x5B, 0x5B, 0x5B
e85: dd 0x00000000, 0x00000000, 0x00060111, 0x00000095
    dw 0xF
b86_0:
    db 0x5B, 0x5A, 0x5A, 0x5B, 0x5A, 0x5A, 0x5B
e86: dd 0x00000000, 0x00000002, 0x00060213, 0x00000095
    dw 0xF
b87_0:
    db 0x5B, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5B, 0x5B
e87: dd 0x00000000, 0x00000000, 0x00060317, 0x00000095
    dw 0xF
b88_0:
    db 0x5B, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5B, 0x5A, 0x5B
e88: dd 0x00000000, 0x0000FFFA, 0x00060416, 0x00000095
    dw 0xF
b89_0:
    db 0x5B, 0x5A, 0x5A, 0x5A, 0x5B, 0x5A, 0x5B
e89: dd 0x00000000, 0x00000001, 0x00060515, 0x00000095
    dw 0xF
b90_0:
    db 0x5B, 0x5B
e90: dd 0x00000000, 0x00000000, 0x000600E0, 0x00000895
    dw 0xF
b91_0:
    db 0x5B, 0x5B, 0x5B
e91: dd 0x00000000, 0x00000000, 0x000601DF, 0x00000095
    dw 0xF
b92_0:
    db 0x5B, 0x5A, 0x5A, 0x5B, 0x5A, 0x5A, 0x5B
e92: dd 0x00000000, 0x00000002, 0x000602DD, 0x00000095
    dw 0xF
b93_0:
    db 0x5B, 0x5B, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5B
e93: dd 0x00000000, 0x00000000, 0x000603D9, 0x00000095
    dw 0xF
b94_0:
    db 0x5B, 0x5A, 0x5B, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5B
e94: dd 0x00000000, 0x0000FFFA, 0x000604DA, 0x00000095
    dw 0xF
b95_0:
    db 0x5B, 0x5A, 0x5B, 0x5A, 0x5A, 0x5A, 0x5B
e95: dd 0x00000000, 0x00000001, 0x000605DD, 0x00000095
    dw 0xF
b96_0:
    db 0x5B, 0x3C, 0x5B, 0x3C
e96: dd 0x00000000, 0x00010000, 0x5A5A0410, 0x00000895
    dw 0xF
b97_0:
    db 0x5B, 0x3C, 0x5B, 0x3C, 0x5B, 0x3C
e97: dd 0x00000000, 0xA5A50000, 0x5A5A0512, 0x00000095
    dw 0xF
b98_0:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C
e98: dd 0x00000000, 0xA5A50002, 0x5A5A0616, 0x00000095
    dw 0xF
b99_0:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C
    db 0x5B, 0x3C
e99: dd 0x00000000, 0xA5A50000, 0x5A5A071E, 0x00000095
    dw 0xF
b100_0:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C
e100: dd 0x00000000, 0x00010000, 0x5A5A0816, 0x00000044
    dw 0xF
b101_0:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C
e101: dd 0x00000000, 0xA5A50001, 0x5A5A0919, 0x00000095
    dw 0xF
b102_0:
    db 0x5B, 0x3C, 0x5B, 0x3C
e102: dd 0x00000000, 0x00010000, 0x5A5A04E0, 0x00000895
    dw 0xF
b103_0:
    db 0x5B, 0x3C, 0x5B, 0x3C, 0x5B, 0x3C
e103: dd 0x00000000, 0xA5A50000, 0x5A5A05DE, 0x00000095
    dw 0xF
b104_0:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C
e104: dd 0x00000000, 0xA5A50002, 0x5A5A06DA, 0x00000095
    dw 0xF
b105_0:
    db 0x5B, 0x3C, 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C
    db 0x5B, 0x3C
e105: dd 0x00000000, 0xA5A50000, 0x5A5A07D2, 0x00000095
    dw 0xF
b106_0:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C
e106: dd 0x00000000, 0x00010000, 0x5A5A08DA, 0x00000044
    dw 0xF
b107_0:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C
e107: dd 0x00000000, 0xA5A50001, 0x5A5A09D9, 0x00000095
    dw 0xF
b108_0:
    db 0x5B, 0x3C, 0x5B, 0x3C
e108: dd 0x00000000, 0x00000000, 0x00060010, 0x00000895
    dw 0xF
b109_0:
    db 0x5B, 0x3C, 0x5B, 0x3C, 0x5B, 0x3C
e109: dd 0x00000000, 0x00000000, 0x00060112, 0x00000095
    dw 0xF
b110_0:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C
e110: dd 0x00000000, 0x00000002, 0x00060216, 0x00000095
    dw 0xF
b111_0:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C
    db 0x5B, 0x3C
e111: dd 0x00000000, 0x00000000, 0x0006031E, 0x00000095
    dw 0xF
b112_0:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C, 0x5A, 0x3C
    db 0x5B, 0x3C
e112: dd 0x00000000, 0x0000FFFA, 0x0006041C, 0x00000095
    dw 0xF
b113_0:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C
e113: dd 0x00000000, 0x00000001, 0x00060519, 0x00000095
    dw 0xF
b114_0:
    db 0x5B, 0x3C, 0x5B, 0x3C
e114: dd 0x00000000, 0x00000000, 0x000600E0, 0x00000895
    dw 0xF
b115_0:
    db 0x5B, 0x3C, 0x5B, 0x3C, 0x5B, 0x3C
e115: dd 0x00000000, 0x00000000, 0x000601DE, 0x00000095
    dw 0xF
b116_0:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C
e116: dd 0x00000000, 0x00000002, 0x000602DA, 0x00000095
    dw 0xF
b117_0:
    db 0x5B, 0x3C, 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C
    db 0x5B, 0x3C
e117: dd 0x00000000, 0x00000000, 0x000603D2, 0x00000095
    dw 0xF
b118_0:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C
    db 0x5B, 0x3C
e118: dd 0x00000000, 0x0000FFFA, 0x000604D4, 0x00000095
    dw 0xF
b119_0:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C
e119: dd 0x00000000, 0x00000001, 0x000605D9, 0x00000095
    dw 0xF
b120_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
e120: dd 0x00000000, 0x00010000, 0x5A5A0410, 0x00000895
    dw 0xF
b121_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
e121: dd 0x00000000, 0xA5A50000, 0x5A5A0514, 0x00000095
    dw 0xF
b122_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
e122: dd 0x00000000, 0xA5A50002, 0x5A5A061C, 0x00000095
    dw 0xF
b123_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
    db 0x5B, 0x3C, 0x22, 0x11
e123: dd 0x00000000, 0xA5A50000, 0x5A5A072C, 0x00000095
    dw 0xF
b124_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
    db 0x5B, 0x3C, 0x22, 0x11
e124: dd 0x00000000, 0x00010000, 0x5A5A081C, 0x00000044
    dw 0xF
b125_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
e125: dd 0x00000000, 0xA5A50001, 0x5A5A0921, 0x00000095
    dw 0xF
b126_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
e126: dd 0x00000000, 0x00010000, 0x5A5A04E0, 0x00000895
    dw 0xF
b127_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
e127: dd 0x00000000, 0xA5A50000, 0x5A5A05DC, 0x00000095
    dw 0xF
b128_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
e128: dd 0x00000000, 0xA5A50002, 0x5A5A06D4, 0x00000095
    dw 0xF
b129_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
    db 0x5B, 0x3C, 0x22, 0x11
e129: dd 0x00000000, 0xA5A50000, 0x5A5A07C4, 0x00000095
    dw 0xF
b130_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
    db 0x5B, 0x3C, 0x22, 0x11
e130: dd 0x00000000, 0x00010000, 0x5A5A08D4, 0x00000044
    dw 0xF
b131_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
e131: dd 0x00000000, 0xA5A50001, 0x5A5A09D1, 0x00000095
    dw 0xF
b132_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
e132: dd 0x00000000, 0x00000000, 0x00060010, 0x00000895
    dw 0xF
b133_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
e133: dd 0x00000000, 0x00000000, 0x00060114, 0x00000095
    dw 0xF
b134_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
e134: dd 0x00000000, 0x00000002, 0x0006021C, 0x00000095
    dw 0xF
b135_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
    db 0x5B, 0x3C, 0x22, 0x11
e135: dd 0x00000000, 0x00000000, 0x0006032C, 0x00000095
    dw 0xF
b136_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
    db 0x5B, 0x3C, 0x22, 0x11
e136: dd 0x00000000, 0x0000FFFA, 0x00060428, 0x00000095
    dw 0xF
b137_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
e137: dd 0x00000000, 0x00000001, 0x00060521, 0x00000095
    dw 0xF
b138_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
e138: dd 0x00000000, 0x00000000, 0x000600E0, 0x00000895
    dw 0xF
b139_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
e139: dd 0x00000000, 0x00000000, 0x000601DC, 0x00000095
    dw 0xF
b140_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
e140: dd 0x00000000, 0x00000002, 0x000602D4, 0x00000095
    dw 0xF
b141_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
    db 0x5B, 0x3C, 0x22, 0x11
e141: dd 0x00000000, 0x00000000, 0x000603C4, 0x00000095
    dw 0xF
b142_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
    db 0x5B, 0x3C, 0x22, 0x11
e142: dd 0x00000000, 0x0000FFFA, 0x000604C8, 0x00000095
    dw 0xF
b143_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
e143: dd 0x00000000, 0x00000001, 0x000605D1, 0x00000095
    dw 0xF
b144_0:
    db 0xDA, 0xDA, 0x5A, 0xDA, 0x5A
b144_1:
    db 0x5A, 0xDA, 0xDA, 0xDA, 0xDA
e144: dd 0x00000000, 0xA5A50001, 0x5A5A0003, 0x00000044
    dw 0xF
b145_0:
    db 0xDA, 0xDA, 0xDA, 0xDA, 0x5A
b145_1:
    db 0x5A, 0xDA, 0x5A, 0xDA, 0xDA
e145: dd 0x00000000, 0xA5A50001, 0x5A5AFFFC, 0x00000044
    dw 0xF
b146_0:
    db 0x5A, 0xBC, 0x5A, 0x3C, 0x5A, 0x3C
b146_1:
    db 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC
e146: dd 0x00000000, 0xA5A50000, 0x5A5A0004, 0x00000044
    dw 0xF
b147_0:
    db 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C
b147_1:
    db 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0xBC
e147: dd 0x00000000, 0xA5A50000, 0x5A5AFFFA, 0x00000044
    dw 0xF
b148_0:
    db 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
b148_1:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91
e148: dd 0x00000000, 0xA5A50000, 0x5A5A0008, 0x00000044
    dw 0xF
b149_0:
    db 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
b149_1:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91
e149: dd 0x00000000, 0xA5A50000, 0x5A5AFFF4, 0x00000044
    dw 0xF
b150_0:
    db 0x5A, 0x5A, 0x5B, 0x5A, 0x5B
b150_1:
    db 0x5B, 0x5A, 0x5A, 0x5A, 0x5A
e150: dd 0x00000000, 0xA5A50001, 0x5A5A0003, 0x00000095
    dw 0xF
b151_0:
    db 0x5A, 0x5A, 0x5A, 0x5A, 0x5B
b151_1:
    db 0x5B, 0x5A, 0x5B, 0x5A, 0x5A
e151: dd 0x00000000, 0xA5A50001, 0x5A5AFFFC, 0x00000095
    dw 0xF
b152_0:
    db 0x5A, 0x3C, 0x5B, 0x3C, 0x5B, 0x3C
b152_1:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C
e152: dd 0x00000000, 0xA5A50000, 0x5A5A0004, 0x00000095
    dw 0xF
b153_0:
    db 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C
b153_1:
    db 0x5B, 0x3C, 0x5B, 0x3C, 0x5A, 0x3C
e153: dd 0x00000000, 0xA5A50000, 0x5A5AFFFA, 0x00000095
    dw 0xF
b154_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
b154_1:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
e154: dd 0x00000000, 0xA5A50000, 0x5A5A0008, 0x00000095
    dw 0xF
b155_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
b155_1:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
e155: dd 0x00000000, 0xA5A50000, 0x5A5AFFF4, 0x00000095
    dw 0xF
b156_0:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
    db 0x5A, 0x3C, 0x22, 0x11
e156: dd 0x0000000D, 0x00000004, 0x00001000, 0x00000044
    dw 0xF
e156_h: dd 0x00000001, f_e4_a32, 0x00000000, 0x00000000
    dw 0xF
b157_0:
    db 0x5A, 0x3C, 0x5A, 0xBC
e157: dd 0x0000000D, 0x00000002, 0x00000FFF, 0x00000885
    dw 0xF
e157_h: dd 0x00000001, f_ne2_a32, 0x00000000, 0x00000000
    dw 0xF
b158_0:
    db 0x5A, 0x3C, 0x5B, 0x3C
b158_1:
    db 0x5B, 0x3C, 0x5A, 0x3C
e158: dd 0x0000000D, 0xA5A50002, 0x5A5AFFFF, 0x00000044
    dw 0xF
e158_h: dd 0x00000001, f_e2_a16, 0x00000000, 0x00000000
    dw 0xF
e159: dd 0x00000000, 0x00000000, 0x00000100, 0x00000895
    dw 0xF
e160: dd 0x0000000D, 0x00000002, 0x00000100, 0x00000895
    dw 0xF
e160_h: dd 0x00000001, f_ne1_a32, 0x00000000, 0x00000000
    dw 0xF
b161_0:
    db 0x5A, 0x5A, 0x5A, 0x5A, 0x5B
e161: dd 0x0000000D, 0x00000002, 0xFFFFFFFF, 0x00000044
    dw 0xF
e161_h: dd 0x00000001, f_e1_a32, 0x00000000, 0x00000000
    dw 0xF
b162_0:
    db 0x5A, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA
    db 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0x5A
e162_d: dd 0x00000001, 0x0000000A, 0x0006100A, 0x00000001
    dw 0xF
e162_t: dd 0x00000001, f_ne1_a32, 0x00000881, 0x00000000
    dw 0x7
e162: dd 0x00000000, 0x00000000, 0x00061014, 0x00000881
    dw 0xF
b163_0:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C
    db 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C
e163_d: dd 0x00000001, 0x00000004, 0x00061110, 0x00000002
    dw 0xF
e163_t: dd 0x00000001, f_e2_a32, 0x00000044, 0x00000000
    dw 0x7
e163: dd 0x00000000, 0x00000000, 0x00061108, 0x00000044
    dw 0xF
b164_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91
    db 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
e164_d: dd 0x00000001, 0x00000000, 0x00061218, 0x00000004
    dw 0xF
e164_t: dd 0x00000001, f_ne4_a32_e, 0x00000885, 0x00000000
    dw 0x7
e164: dd 0x00000000, 0x00000000, 0x00061218, 0x00000885
    dw 0xF
b165_0:
    db 0x5A, 0xDA, 0xDA, 0xDA, 0xDA, 0x5A, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0x5A
e165_d: dd 0x00000001, 0x00000005, 0x00061305, 0x00000008
    dw 0xF
e165_t: dd 0x00000001, f_ne1_a32_e, 0x00000044, 0x00000000
    dw 0x7
e165: dd 0x00000000, 0x00000005, 0x00061305, 0x00000044
    dw 0xF
b166_0:
    db 0x5B, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5B
e166_d: dd 0x00000001, 0xA5A50004, 0x5A5A0104, 0x00000001
    dw 0xF
e166_t: dd 0x00000001, f_e1_a16, 0x00000044, 0x00000000
    dw 0x7
e166: dd 0x00000000, 0xA5A50000, 0x5A5A0108, 0x00000044
    dw 0xF
b167_0:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C
e167_d: dd 0x00000001, 0x00000001, 0x0006140B, 0x00000002
    dw 0xF
e167_t: dd 0x00000001, f_e2_a32, 0x00000044, 0x00000000
    dw 0x7
e167: dd 0x00000000, 0x00000000, 0x0006140D, 0x00000044
    dw 0xF
; the twelve REP SCAS forms (66 / 67 prefixes, then F2 / F3), each followed by RET
f_ne1_a16:
    db 0x67, 0xF2, 0xAE
f_ne1_a16_e:
    ret
f_ne1_a32:
    db 0xF2, 0xAE
f_ne1_a32_e:
    ret
f_ne2_a16:
    db 0x66, 0x67, 0xF2, 0xAF
f_ne2_a16_e:
    ret
f_ne2_a32:
    db 0x66, 0xF2, 0xAF
f_ne2_a32_e:
    ret
f_ne4_a16:
    db 0x67, 0xF2, 0xAF
f_ne4_a16_e:
    ret
f_ne4_a32:
    db 0xF2, 0xAF
f_ne4_a32_e:
    ret
f_e1_a16:
    db 0x67, 0xF3, 0xAE
f_e1_a16_e:
    ret
f_e1_a32:
    db 0xF3, 0xAE
f_e1_a32_e:
    ret
f_e2_a16:
    db 0x66, 0x67, 0xF3, 0xAF
f_e2_a16_e:
    ret
f_e2_a32:
    db 0x66, 0xF3, 0xAF
f_e2_a32_e:
    ret
f_e4_a16:
    db 0x67, 0xF3, 0xAF
f_e4_a16_e:
    ret
f_e4_a32:
    db 0xF3, 0xAF
f_e4_a32_e:
    ret
align 8
idt:
    dw ex_00, 0x0008, 0x8E00, 0x0000   ; vector 00h
    dw db_handler, 0x0008, 0x8E00, 0x0000   ; vector 01h
    dw ex_02, 0x0008, 0x8E00, 0x0000   ; vector 02h
    dw ex_03, 0x0008, 0x8E00, 0x0000   ; vector 03h
    dw ex_04, 0x0008, 0x8E00, 0x0000   ; vector 04h
    dw ex_05, 0x0008, 0x8E00, 0x0000   ; vector 05h
    dw ex_06, 0x0008, 0x8E00, 0x0000   ; vector 06h
    dw ex_07, 0x0008, 0x8E00, 0x0000   ; vector 07h
    dw ex_08, 0x0008, 0x8E00, 0x0000   ; vector 08h
    dw ex_09, 0x0008, 0x8E00, 0x0000   ; vector 09h
    dw ex_0a, 0x0008, 0x8E00, 0x0000   ; vector 0Ah
    dw ex_0b, 0x0008, 0x8E00, 0x0000   ; vector 0Bh
    dw ex_0c, 0x0008, 0x8E00, 0x0000   ; vector 0Ch
    dw gp_handler, 0x0008, 0x8E00, 0x0000   ; vector 0Dh
    dw ex_0e, 0x0008, 0x8E00, 0x0000   ; vector 0Eh
    dw ex_0f, 0x0008, 0x8E00, 0x0000   ; vector 0Fh
    dw ex_10, 0x0008, 0x8E00, 0x0000   ; vector 10h
    dw ex_11, 0x0008, 0x8E00, 0x0000   ; vector 11h
    dw ex_12, 0x0008, 0x8E00, 0x0000   ; vector 12h
    dw ex_13, 0x0008, 0x8E00, 0x0000   ; vector 13h
    dw ex_14, 0x0008, 0x8E00, 0x0000   ; vector 14h
    dw ex_15, 0x0008, 0x8E00, 0x0000   ; vector 15h
    dw ex_16, 0x0008, 0x8E00, 0x0000   ; vector 16h
    dw ex_17, 0x0008, 0x8E00, 0x0000   ; vector 17h
    dw ex_18, 0x0008, 0x8E00, 0x0000   ; vector 18h
    dw ex_19, 0x0008, 0x8E00, 0x0000   ; vector 19h
    dw ex_1a, 0x0008, 0x8E00, 0x0000   ; vector 1Ah
    dw ex_1b, 0x0008, 0x8E00, 0x0000   ; vector 1Bh
    dw ex_1c, 0x0008, 0x8E00, 0x0000   ; vector 1Ch
    dw ex_1d, 0x0008, 0x8E00, 0x0000   ; vector 1Dh
    dw ex_1e, 0x0008, 0x8E00, 0x0000   ; vector 1Eh
    dw ex_1f, 0x0008, 0x8E00, 0x0000   ; vector 1Fh
idt_end:
idt_desc:
    dw idt_end - idt - 1
    dd idt + 0x00010000
align 8
gdt:
    dq 0x0000000000000000   ; 00: null
    dq 0x00CF9B010000FFFF   ; 08: ring-0 code, base 10000h, 4 GB
    dq 0x00CF93010000FFFF   ; 10: ring-0 data, base 10000h, 4 GB
    dq 0x00CF93000000FFFF   ; 18: flat data, base 0, 4 GB
    dq 0x004093070000FFFF   ; 20: data, base 70000h, limit FFFFh (bytes)
    dq 0x0040930620000FFF   ; 28: data, base 62000h, limit 0FFFh (bytes)
gdt_end:
gdt_desc:
    dw gdt_end - gdt - 1
    dd gdt + 0x00010000

align 4
mism:      dd 0
gp_count:  dd 0
gp_eip:    dd 0
gp_err:    dd 0
gp_flags:  dd 0
gp_resume: dd 0
gp_ecx:    dd 0
gp_edi:    dd 0
db_count:  dd 0
db_eip:    dd 0
db_flags:  dd 0
db_dr6:    dd 0
db_ecx:    dd 0
db_edi:    dd 0
e_end: dd 0x0000FFFF, 0x00000000, 0x00000000, 0x00000000
    dw 0x0
