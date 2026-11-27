; p2i_scas_intr.asm (written by gen_p2i_scas.py; edit_r1_scas, REP SCAS in six words per element)
; Protected mode, 32-bit code. Four long scans over zero memory (REPNE SCASB 8192 bytes;
; REPE SCASD DF=1 3000 dwords; REPE SCASW a16 CX = 6000 with ECX / EDI upper halves set;
; REPNE SCASB a16 DF=1 CX = 3000h), each interrupted 3 times by INTR (vector 20h, the
; bench's signal port, 1500 cycles after each arming; the handler re-arms). The handler
; checks: frame EIP = the instruction (cut between elements), 0 < ECX < ECX0, EDI moved by
; exactly the elements done (address size), the upper halves kept, ZF = the value that
; goes on; it ANDs these five bits into a mask. Records (timing-independent): {0, ECX,
; EDI, FLAGS} after the scan, {20h, interrupts, mask (1Fh), 0}. Run it at the pacer rates
; 0, 51401 and 102802 too: the interrupts then also come while the pacer holds the loop.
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
    mov dx, SIGNAL_VECTOR_PORT
    mov al, 0x20
    out dx, al
    mov dx, SIGNAL_INSTR_PORT
    xor ax, ax
    out dx, ax
    mov dx, SIGNAL_CYCLES_PORT
    mov ax, 1500
    out dx, ax

; scan 0: REPNE SCASB a32 DF=0 ECX=00002000 EDI=00040000, ES 18h
c0:
    mov dword [irq_n], 0
    mov dword [irq_ok], 0x1F
    mov dword [irq_k], 3
    mov dword [cur_insn], f_ne1_a32
    mov dword [cur_ecx0], 0x00002000
    mov dword [cur_edi0], 0x00040000
    mov dword [cur_step], 0x00000001
    mov dword [cur_am], 0xFFFFFFFF
    mov dword [cur_zfc], 0x00
    mov ax, 0x18
    mov es, ax
    mov dx, SIGNAL_PORT
    mov al, 1
    out dx, al
    mov eax, 0x0000005A
    mov ecx, 0x00002000
    mov edi, 0x00040000
    push dword 0x00000200
    popfd
    call f_ne1_a32
    cli
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e0
    call emit_cmp
    mov ebp, 0x20
    mov ecx, [irq_n]
    mov edi, [irq_ok]
    xor ebx, ebx
    mov esi, e0_i
    call emit_cmp

; scan 1: REPE SCASD a32 DF=1 ECX=00000BB8 EDI=0004FFFC, ES 18h
c1:
    mov dword [irq_n], 0
    mov dword [irq_ok], 0x1F
    mov dword [irq_k], 3
    mov dword [cur_insn], f_e4_a32
    mov dword [cur_ecx0], 0x00000BB8
    mov dword [cur_edi0], 0x0004FFFC
    mov dword [cur_step], 0xFFFFFFFC
    mov dword [cur_am], 0xFFFFFFFF
    mov dword [cur_zfc], 0x40
    mov ax, 0x18
    mov es, ax
    mov dx, SIGNAL_PORT
    mov al, 1
    out dx, al
    mov eax, 0x00000000
    mov ecx, 0x00000BB8
    mov edi, 0x0004FFFC
    push dword 0x00000640
    popfd
    call f_e4_a32
    cli
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e1
    call emit_cmp
    mov ebp, 0x20
    mov ecx, [irq_n]
    mov edi, [irq_ok]
    xor ebx, ebx
    mov esi, e1_i
    call emit_cmp

; scan 2: REPE SCASW a16 DF=0 ECX=A5A51770 EDI=5A5A1000, ES 20h
c2:
    mov dword [irq_n], 0
    mov dword [irq_ok], 0x1F
    mov dword [irq_k], 3
    mov dword [cur_insn], f_e2_a16
    mov dword [cur_ecx0], 0xA5A51770
    mov dword [cur_edi0], 0x5A5A1000
    mov dword [cur_step], 0x00000002
    mov dword [cur_am], 0x0000FFFF
    mov dword [cur_zfc], 0x40
    mov ax, 0x20
    mov es, ax
    mov dx, SIGNAL_PORT
    mov al, 1
    out dx, al
    mov eax, 0x00000000
    mov ecx, 0xA5A51770
    mov edi, 0x5A5A1000
    push dword 0x00000240
    popfd
    call f_e2_a16
    cli
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e2
    call emit_cmp
    mov ebp, 0x20
    mov ecx, [irq_n]
    mov edi, [irq_ok]
    xor ebx, ebx
    mov esi, e2_i
    call emit_cmp

; scan 3: REPNE SCASB a16 DF=1 ECX=A5A53000 EDI=5A5AFFF0, ES 20h
c3:
    mov dword [irq_n], 0
    mov dword [irq_ok], 0x1F
    mov dword [irq_k], 3
    mov dword [cur_insn], f_ne1_a16
    mov dword [cur_ecx0], 0xA5A53000
    mov dword [cur_edi0], 0x5A5AFFF0
    mov dword [cur_step], 0xFFFFFFFF
    mov dword [cur_am], 0x0000FFFF
    mov dword [cur_zfc], 0x00
    mov ax, 0x20
    mov es, ax
    mov dx, SIGNAL_PORT
    mov al, 1
    out dx, al
    mov eax, 0x0000005A
    mov ecx, 0xA5A53000
    mov edi, 0x5A5AFFF0
    push dword 0x00000600
    popfd
    call f_ne1_a16
    cli
    pushfd
    pop ebx
    and ebx, 0x8D5
    xor ebp, ebp
    mov esi, e3
    call emit_cmp
    mov ebp, 0x20
    mov ecx, [irq_n]
    mov edi, [irq_ok]
    xor ebx, ebx
    mov esi, e3_i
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


; INTR (vector 20h): the instruction must have been cut between two elements; AND the five
; checks into [irq_ok]; re-arm the bench's INTR until [irq_k] interrupts
irq_handler:
    push eax
    push ebx
    push edx
    inc dword [irq_n]
    xor ebx, ebx
    mov eax, [esp+12]
    cmp eax, [cur_insn]
    jne .n1
    or ebx, 1
.n1:
    mov eax, ecx
    and eax, [cur_am]
    jz .n2
    mov edx, [cur_ecx0]
    and edx, [cur_am]
    cmp eax, edx
    je .n2
    or ebx, 2
.n2:
    mov eax, [cur_ecx0]
    sub eax, ecx
    imul eax, [cur_step]
    and eax, [cur_am]
    mov edx, edi
    sub edx, [cur_edi0]
    and edx, [cur_am]
    cmp eax, edx
    jne .n3
    or ebx, 4
.n3:
    mov eax, ecx
    xor eax, [cur_ecx0]
    mov edx, edi
    xor edx, [cur_edi0]
    or eax, edx
    mov edx, [cur_am]
    not edx
    test eax, edx
    jnz .n4
    or ebx, 8
.n4:
    mov eax, [esp+20]
    and eax, 0x40
    cmp eax, [cur_zfc]
    jne .n5
    or ebx, 16
.n5:
    and [irq_ok], ebx
    mov eax, [irq_n]
    cmp eax, [irq_k]
    jae .done
    mov dx, SIGNAL_PORT
    mov al, 1
    out dx, al
.done:
    pop edx
    pop ebx
    pop eax
    iretd

ex_00:
    mov eax, 0x00
    jmp unexp
ex_01:
    mov eax, 0x01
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
ex_0d:
    mov eax, 0x0D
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

e0: dd 0x00000000, 0x00000000, 0x00042000, 0x00000004
    dw 0xF
e0_i: dd 0x00000020, 0x00000003, 0x0000001F, 0x00000000
    dw 0xF
e1: dd 0x00000000, 0x00000000, 0x0004D11C, 0x00000044
    dw 0xF
e1_i: dd 0x00000020, 0x00000003, 0x0000001F, 0x00000000
    dw 0xF
e2: dd 0x00000000, 0xA5A50000, 0x5A5A3EE0, 0x00000044
    dw 0xF
e2_i: dd 0x00000020, 0x00000003, 0x0000001F, 0x00000000
    dw 0xF
e3: dd 0x00000000, 0xA5A50000, 0x5A5ACFF0, 0x00000004
    dw 0xF
e3_i: dd 0x00000020, 0x00000003, 0x0000001F, 0x00000000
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
    dw ex_01, 0x0008, 0x8E00, 0x0000   ; vector 01h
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
    dw ex_0d, 0x0008, 0x8E00, 0x0000   ; vector 0Dh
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
    dw irq_handler, 0x0008, 0x8E00, 0x0000   ; vector 20h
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
gdt_end:
gdt_desc:
    dw gdt_end - gdt - 1
    dd gdt + 0x00010000

align 4
mism:      dd 0
irq_n:     dd 0
irq_ok:    dd 0
irq_k:     dd 0
cur_insn:  dd 0
cur_ecx0:  dd 0
cur_edi0:  dd 0
cur_step:  dd 0
cur_am:    dd 0
cur_zfc:   dd 0
e_end: dd 0x0000FFFF, 0x00000000, 0x00000000, 0x00000000
    dw 0x0
