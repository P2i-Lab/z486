; p2i_scas_pflat.asm (written by gen_p2i_scas.py; edit_r1_scas, REP SCAS in six words per element)
; Protected mode with paging (started by the bench: CR0 = 80000011h, CS / DS / SS base
; 10000h, ES / FS / GS flat; page directory at 0, page table at 1000h, both mapped at
; their own address). Scan pages 20000h-27000h, 40000h and 4F000h; each case sets which
; are present (PTEs through FS, INVLPG) and fills them through aliases at +10000h. The
; #PF handler logs CR2, the error code, ECX, EDI, the frame's EIP and EFLAGS, maps the
; page and returns: the instruction restarts. Records per fault {0Eh, CR2, ECX, EDI},
; {error code, frame EIP, FLAGS, RF (not compared)}; then {0, ECX, EDI, FLAGS} and
; {faults, 0, 0, 0}. A core that moves EDI or ECX before an element's read is known good
; fails here (edit_r1_scas BAD=2, BAD=6).
; Results: groups of four words to port E4 (compared with the model of the generator),
; last {FFFF, mismatches, 0, 0}; then 01 (no mismatch) or FF to port E0.

BITS 32
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

    jmp start

start:
    cli
    cld
    lgdt [gdt_desc]
    lidt [idt_desc]
    mov esp, 0xF000
    mov dword [mism], 0

; case 0: REPNE SCASB a32 DF=0 ECX=00000020 EDI=00020FF8, ES 18h, into the missing page 21000h
c0:
    mov eax, 0x255
    call set_pages
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b0_0
    mov edi, 0x00030FF7
    mov ecx, 9
    rep movsb
    mov esi, b0_1
    mov edi, 0x00031000
    mov ecx, 25
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov dword [pf_n], 0
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000020
    mov edi, 0x00020FF8
    push dword 0x00000897
    popfd
    call f_ne1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    mov ebp, 0x0E
    mov ecx, [pf_log + 8]
    mov edi, [pf_log + 12]
    mov ebx, [pf_log + 0]
    xchg ecx, ebx
    xchg edi, ebx
    mov esi, e0_f0
    call emit_cmp
    mov ebp, [pf_log + 4]
    mov ecx, [pf_log + 16]
    mov edi, [pf_log + 20]
    and edi, 0x8D5
    mov ebx, [pf_log + 20]
    and ebx, 0x10000
    mov esi, e0_g0
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e0
    call emit_cmp
    mov ebp, [pf_n]
    xor ecx, ecx
    xor edi, edi
    xor ebx, ebx
    mov esi, e0_n
    call emit_cmp

; case 1: REPE SCASW a32 DF=0 ECX=00000008 EDI=00022FF9, ES 18h, misaligned word crossing into 23000h, stops at 6
c1:
    mov eax, 0x255
    call set_pages
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b1_0
    mov edi, 0x00032FF7
    mov ecx, 9
    rep movsb
    mov esi, b1_1
    mov edi, 0x00033000
    mov ecx, 11
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov dword [pf_n], 0
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000008
    mov edi, 0x00022FF9
    push dword 0x00000897
    popfd
    call f_e2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    mov ebp, 0x0E
    mov ecx, [pf_log + 8]
    mov edi, [pf_log + 12]
    mov ebx, [pf_log + 0]
    xchg ecx, ebx
    xchg edi, ebx
    mov esi, e1_f0
    call emit_cmp
    mov ebp, [pf_log + 4]
    mov ecx, [pf_log + 16]
    mov edi, [pf_log + 20]
    and edi, 0x8D5
    mov ebx, [pf_log + 20]
    and ebx, 0x10000
    mov esi, e1_g0
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e1
    call emit_cmp
    mov ebp, [pf_n]
    xor ecx, ecx
    xor edi, edi
    xor ebx, ebx
    mov esi, e1_n
    call emit_cmp

; case 2: REPNE SCASD a32 DF=1 ECX=00000006 EDI=00026004, ES 18h, DF=1 down into 25000h, stops at 4
c2:
    mov eax, 0x255
    call set_pages
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b2_0
    mov edi, 0x00035FEC
    mov ecx, 20
    rep movsb
    mov esi, b2_1
    mov edi, 0x00036000
    mov ecx, 12
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov dword [pf_n], 0
    mov eax, 0x11223C5A
    mov ecx, 0x00000006
    mov edi, 0x00026004
    push dword 0x00000C97
    popfd
    call f_ne4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    mov ebp, 0x0E
    mov ecx, [pf_log + 8]
    mov edi, [pf_log + 12]
    mov ebx, [pf_log + 0]
    xchg ecx, ebx
    xchg edi, ebx
    mov esi, e2_f0
    call emit_cmp
    mov ebp, [pf_log + 4]
    mov ecx, [pf_log + 16]
    mov edi, [pf_log + 20]
    and edi, 0x8D5
    mov ebx, [pf_log + 20]
    and ebx, 0x10000
    mov esi, e2_g0
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e2
    call emit_cmp
    mov ebp, [pf_n]
    xor ecx, ecx
    xor edi, edi
    xor ebx, ebx
    mov esi, e2_n
    call emit_cmp

; case 3: REPE SCASD a32 DF=0 ECX=00000003 EDI=00027000, ES 18h, the first element faults
c3:
    mov eax, 0x255
    call set_pages
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b3_0
    mov edi, 0x00036FFC
    mov ecx, 4
    rep movsb
    mov esi, b3_1
    mov edi, 0x00037000
    mov ecx, 16
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov dword [pf_n], 0
    mov eax, 0x11223C5A
    mov ecx, 0x00000003
    mov edi, 0x00027000
    push dword 0x00000897
    popfd
    call f_e4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    mov ebp, 0x0E
    mov ecx, [pf_log + 8]
    mov edi, [pf_log + 12]
    mov ebx, [pf_log + 0]
    xchg ecx, ebx
    xchg edi, ebx
    mov esi, e3_f0
    call emit_cmp
    mov ebp, [pf_log + 4]
    mov ecx, [pf_log + 16]
    mov edi, [pf_log + 20]
    and edi, 0x8D5
    mov ebx, [pf_log + 20]
    and ebx, 0x10000
    mov esi, e3_g0
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e3
    call emit_cmp
    mov ebp, [pf_n]
    xor ecx, ecx
    xor edi, edi
    xor ebx, ebx
    mov esi, e3_n
    call emit_cmp

; case 4: REPNE SCASD a32 DF=1 ECX=00000004 EDI=00024002, ES 18h, DF=1 dword crossing down into 23000h
c4:
    mov eax, 0x255
    call set_pages
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b4_0
    mov edi, 0x00033FF2
    mov ecx, 14
    rep movsb
    mov esi, b4_1
    mov edi, 0x00034000
    mov ecx, 10
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov dword [pf_n], 0
    mov eax, 0x11223C5A
    mov ecx, 0x00000004
    mov edi, 0x00024002
    push dword 0x00000C97
    popfd
    call f_ne4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    mov ebp, 0x0E
    mov ecx, [pf_log + 8]
    mov edi, [pf_log + 12]
    mov ebx, [pf_log + 0]
    xchg ecx, ebx
    xchg edi, ebx
    mov esi, e4_f0
    call emit_cmp
    mov ebp, [pf_log + 4]
    mov ecx, [pf_log + 16]
    mov edi, [pf_log + 20]
    and edi, 0x8D5
    mov ebx, [pf_log + 20]
    and ebx, 0x10000
    mov esi, e4_g0
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e4
    call emit_cmp
    mov ebp, [pf_n]
    xor ecx, ecx
    xor edi, edi
    xor ebx, ebx
    mov esi, e4_n
    call emit_cmp

; case 5: REPNE SCASB a16 DF=0 ECX=A5A5000A EDI=5A5AFFFC, ES 20h, a16, DI wraps into the missing page 40000h
c5:
    mov eax, 0x255
    call set_pages
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b5_0
    mov edi, 0x00050000
    mov ecx, 7
    rep movsb
    mov esi, b5_1
    mov edi, 0x0005FFFB
    mov ecx, 5
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov dword [pf_n], 0
    mov eax, 0x7E7E7E5A
    mov ecx, 0xA5A5000A
    mov edi, 0x5A5AFFFC
    push dword 0x00000897
    popfd
    call f_ne1_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    mov ebp, 0x0E
    mov ecx, [pf_log + 8]
    mov edi, [pf_log + 12]
    mov ebx, [pf_log + 0]
    xchg ecx, ebx
    xchg edi, ebx
    mov esi, e5_f0
    call emit_cmp
    mov ebp, [pf_log + 4]
    mov ecx, [pf_log + 16]
    mov edi, [pf_log + 20]
    and edi, 0x8D5
    mov ebx, [pf_log + 20]
    and ebx, 0x10000
    mov esi, e5_g0
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e5
    call emit_cmp
    mov ebp, [pf_n]
    xor ecx, ecx
    xor edi, edi
    xor ebx, ebx
    mov esi, e5_n
    call emit_cmp

; case 6: REPE SCASW a16 DF=1 ECX=A5A50005 EDI=5A5A0004, ES 20h, a16 DF=1, DI wraps into the missing page 4F000h
c6:
    mov eax, 0x155
    call set_pages
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b6_0
    mov edi, 0x00050000
    mov ecx, 8
    rep movsb
    mov esi, b6_1
    mov edi, 0x0005FFFA
    mov ecx, 6
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov dword [pf_n], 0
    mov eax, 0x7E7E3C5A
    mov ecx, 0xA5A50005
    mov edi, 0x5A5A0004
    push dword 0x00000C97
    popfd
    call f_e2_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    mov ebp, 0x0E
    mov ecx, [pf_log + 8]
    mov edi, [pf_log + 12]
    mov ebx, [pf_log + 0]
    xchg ecx, ebx
    xchg edi, ebx
    mov esi, e6_f0
    call emit_cmp
    mov ebp, [pf_log + 4]
    mov ecx, [pf_log + 16]
    mov edi, [pf_log + 20]
    and edi, 0x8D5
    mov ebx, [pf_log + 20]
    and ebx, 0x10000
    mov esi, e6_g0
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e6
    call emit_cmp
    mov ebp, [pf_n]
    xor ecx, ecx
    xor edi, edi
    xor ebx, ebx
    mov esi, e6_n
    call emit_cmp

; case 7: REPNE SCASB a32 DF=0 ECX=00001010 EDI=00020FFE, ES 18h, two faults: 21000h and 22000h
c7:
    mov eax, 0x251
    call set_pages
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b7_0
    mov edi, 0x00030FFD
    mov ecx, 3
    rep movsb
    mov edi, 0x00031000
    mov ecx, 4096
    mov al, 0xDA
    rep stosb
    mov esi, b7_2
    mov edi, 0x00032000
    mov ecx, 15
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov dword [pf_n], 0
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00001010
    mov edi, 0x00020FFE
    push dword 0x00000897
    popfd
    call f_ne1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    mov ebp, 0x0E
    mov ecx, [pf_log + 8]
    mov edi, [pf_log + 12]
    mov ebx, [pf_log + 0]
    xchg ecx, ebx
    xchg edi, ebx
    mov esi, e7_f0
    call emit_cmp
    mov ebp, [pf_log + 4]
    mov ecx, [pf_log + 16]
    mov edi, [pf_log + 20]
    and edi, 0x8D5
    mov ebx, [pf_log + 20]
    and ebx, 0x10000
    mov esi, e7_g0
    call emit_cmp
    mov ebp, 0x0E
    mov ecx, [pf_log + 40]
    mov edi, [pf_log + 44]
    mov ebx, [pf_log + 32]
    xchg ecx, ebx
    xchg edi, ebx
    mov esi, e7_f1
    call emit_cmp
    mov ebp, [pf_log + 36]
    mov ecx, [pf_log + 48]
    mov edi, [pf_log + 52]
    and edi, 0x8D5
    mov ebx, [pf_log + 52]
    and ebx, 0x10000
    mov esi, e7_g1
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e7
    call emit_cmp
    mov ebp, [pf_n]
    xor ecx, ecx
    xor edi, edi
    xor ebx, ebx
    mov esi, e7_n
    call emit_cmp

; case 8: REPE SCASB a32 DF=0 ECX=00000008 EDI=00024FFC, ES 18h, the stopping element is on the missing page
c8:
    mov eax, 0x255
    call set_pages
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b8_0
    mov edi, 0x00034FFB
    mov ecx, 5
    rep movsb
    mov esi, b8_1
    mov edi, 0x00035000
    mov ecx, 5
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov dword [pf_n], 0
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000008
    mov edi, 0x00024FFC
    push dword 0x00000897
    popfd
    call f_e1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    mov ebp, 0x0E
    mov ecx, [pf_log + 8]
    mov edi, [pf_log + 12]
    mov ebx, [pf_log + 0]
    xchg ecx, ebx
    xchg edi, ebx
    mov esi, e8_f0
    call emit_cmp
    mov ebp, [pf_log + 4]
    mov ecx, [pf_log + 16]
    mov edi, [pf_log + 20]
    and edi, 0x8D5
    mov ebx, [pf_log + 20]
    and ebx, 0x10000
    mov esi, e8_g0
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e8
    call emit_cmp
    mov ebp, [pf_n]
    xor ecx, ecx
    xor edi, edi
    xor ebx, ebx
    mov esi, e8_n
    call emit_cmp

; case 9: REPNE SCASW a32 DF=0 ECX=00000009 EDI=00020100, ES 18h, no fault
c9:
    mov eax, 0x255
    call set_pages
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b9_0
    mov edi, 0x000300FE
    mov ecx, 22
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov dword [pf_n], 0
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000009
    mov edi, 0x00020100
    push dword 0x00000897
    popfd
    call f_ne2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e9
    call emit_cmp
    mov ebp, [pf_n]
    xor ecx, ecx
    xor edi, edi
    xor ebx, ebx
    mov esi, e9_n
    call emit_cmp

; case 10: REPE SCASD a32 DF=0 ECX=00000000 EDI=00021000, ES 18h, ECX = 0 on a missing page: no access
c10:
    mov eax, 0x255
    call set_pages
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b10_0
    mov edi, 0x00030FFC
    mov ecx, 4
    rep movsb
    mov esi, b10_1
    mov edi, 0x00031000
    mov ecx, 4
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov dword [pf_n], 0
    mov eax, 0x11223C5A
    mov ecx, 0x00000000
    mov edi, 0x00021000
    push dword 0x00000897
    popfd
    call f_e4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e10
    call emit_cmp
    mov ebp, [pf_n]
    xor ecx, ecx
    xor edi, edi
    xor ebx, ebx
    mov esi, e10_n
    call emit_cmp

; case 11: REPNE SCASB a32 DF=0 ECX=00000001 EDI=00020FFF, ES 18h, the last element ends a present page
c11:
    mov eax, 0x255
    call set_pages
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b11_0
    mov edi, 0x00030FFE
    mov ecx, 2
    rep movsb
    mov esi, b11_1
    mov edi, 0x00031000
    mov ecx, 1
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov dword [pf_n], 0
    mov eax, 0x7E7E7E5A
    mov ecx, 0x00000001
    mov edi, 0x00020FFF
    push dword 0x00000897
    popfd
    call f_ne1_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e11
    call emit_cmp
    mov ebp, [pf_n]
    xor ecx, ecx
    xor edi, edi
    xor ebx, ebx
    mov esi, e11_n
    call emit_cmp

; case 12: REPNE SCASW a32 DF=0 ECX=00000003 EDI=00020FFE, ES 18h, a word at the start of the missing page
c12:
    mov eax, 0x255
    call set_pages
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b12_0
    mov edi, 0x00030FFC
    mov ecx, 4
    rep movsb
    mov esi, b12_1
    mov edi, 0x00031000
    mov ecx, 6
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov dword [pf_n], 0
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000003
    mov edi, 0x00020FFE
    push dword 0x00000897
    popfd
    call f_ne2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    mov ebp, 0x0E
    mov ecx, [pf_log + 8]
    mov edi, [pf_log + 12]
    mov ebx, [pf_log + 0]
    xchg ecx, ebx
    xchg edi, ebx
    mov esi, e12_f0
    call emit_cmp
    mov ebp, [pf_log + 4]
    mov ecx, [pf_log + 16]
    mov edi, [pf_log + 20]
    and edi, 0x8D5
    mov ebx, [pf_log + 20]
    and ebx, 0x10000
    mov esi, e12_g0
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e12
    call emit_cmp
    mov ebp, [pf_n]
    xor ecx, ecx
    xor edi, edi
    xor ebx, ebx
    mov esi, e12_n
    call emit_cmp

; case 13: REPE SCASD a16 DF=0 ECX=A5A50004 EDI=5A5AFFF8, ES 20h, a16 dwords wrapping into 40000h, stops at 3
c13:
    mov eax, 0x255
    call set_pages
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b13_0
    mov edi, 0x00050000
    mov ecx, 12
    rep movsb
    mov esi, b13_1
    mov edi, 0x0005FFF4
    mov ecx, 12
    rep movsb
    mov ax, 0x20
    mov es, ax
    mov dword [pf_n], 0
    mov eax, 0x11223C5A
    mov ecx, 0xA5A50004
    mov edi, 0x5A5AFFF8
    push dword 0x00000897
    popfd
    call f_e4_a16
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    mov ebp, 0x0E
    mov ecx, [pf_log + 8]
    mov edi, [pf_log + 12]
    mov ebx, [pf_log + 0]
    xchg ecx, ebx
    xchg edi, ebx
    mov esi, e13_f0
    call emit_cmp
    mov ebp, [pf_log + 4]
    mov ecx, [pf_log + 16]
    mov edi, [pf_log + 20]
    and edi, 0x8D5
    mov ebx, [pf_log + 20]
    and ebx, 0x10000
    mov esi, e13_g0
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e13
    call emit_cmp
    mov ebp, [pf_n]
    xor ecx, ecx
    xor edi, edi
    xor ebx, ebx
    mov esi, e13_n
    call emit_cmp

; case 14: REPNE SCASW a32 DF=0 ECX=00000002 EDI=00021FFF, ES 18h, a word whose first byte is missing
c14:
    mov eax, 0x255
    call set_pages
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b14_0
    mov edi, 0x00031FFD
    mov ecx, 3
    rep movsb
    mov esi, b14_1
    mov edi, 0x00032000
    mov ecx, 5
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov dword [pf_n], 0
    mov eax, 0x7E7E3C5A
    mov ecx, 0x00000002
    mov edi, 0x00021FFF
    push dword 0x00000897
    popfd
    call f_ne2_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    mov ebp, 0x0E
    mov ecx, [pf_log + 8]
    mov edi, [pf_log + 12]
    mov ebx, [pf_log + 0]
    xchg ecx, ebx
    xchg edi, ebx
    mov esi, e14_f0
    call emit_cmp
    mov ebp, [pf_log + 4]
    mov ecx, [pf_log + 16]
    mov edi, [pf_log + 20]
    and edi, 0x8D5
    mov ebx, [pf_log + 20]
    and ebx, 0x10000
    mov esi, e14_g0
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e14
    call emit_cmp
    mov ebp, [pf_n]
    xor ecx, ecx
    xor edi, edi
    xor ebx, ebx
    mov esi, e14_n
    call emit_cmp

; case 15: REPNE SCASD a32 DF=0 ECX=00000002 EDI=00023FFE, ES 18h, both pages of a dword missing: two faults
c15:
    mov eax, 0x245
    call set_pages
    mov ax, 0x18
    mov es, ax
    cld
    mov esi, b15_0
    mov edi, 0x00033FFA
    mov ecx, 6
    rep movsb
    mov esi, b15_1
    mov edi, 0x00034000
    mov ecx, 10
    rep movsb
    mov ax, 0x18
    mov es, ax
    mov dword [pf_n], 0
    mov eax, 0x11223C5A
    mov ecx, 0x00000002
    mov edi, 0x00023FFE
    push dword 0x00000897
    popfd
    call f_ne4_a32
    pushfd
    pop ebx
    and ebx, 0x8D5
    push ebx
    push ecx
    push edi
    mov ebp, 0x0E
    mov ecx, [pf_log + 8]
    mov edi, [pf_log + 12]
    mov ebx, [pf_log + 0]
    xchg ecx, ebx
    xchg edi, ebx
    mov esi, e15_f0
    call emit_cmp
    mov ebp, [pf_log + 4]
    mov ecx, [pf_log + 16]
    mov edi, [pf_log + 20]
    and edi, 0x8D5
    mov ebx, [pf_log + 20]
    and ebx, 0x10000
    mov esi, e15_g0
    call emit_cmp
    mov ebp, 0x0E
    mov ecx, [pf_log + 40]
    mov edi, [pf_log + 44]
    mov ebx, [pf_log + 32]
    xchg ecx, ebx
    xchg edi, ebx
    mov esi, e15_f1
    call emit_cmp
    mov ebp, [pf_log + 36]
    mov ecx, [pf_log + 48]
    mov edi, [pf_log + 52]
    and edi, 0x8D5
    mov ebx, [pf_log + 52]
    and ebx, 0x10000
    mov esi, e15_g1
    call emit_cmp
    pop edi
    pop ecx
    pop ebx
    xor ebp, ebp
    mov esi, e15
    call emit_cmp
    mov ebp, [pf_n]
    xor ecx, ecx
    xor edi, edi
    xor ebx, ebx
    mov esi, e15_n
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


; set_pages: EAX = the present mask of the ten scan pages (page_list order): their PTEs (page
; table at linear 1000h through FS) and INVLPG of each
set_pages:
    push ebx
    push ecx
    push edx
    push esi
    xor esi, esi
.l:
    movzx ebx, word [page_list + esi*2]
    mov edx, ebx
    shl edx, 12
    xor ecx, ecx
    bt eax, esi
    jnc .np
    lea ecx, [edx + 0x23]
.np:
    mov [fs:0x1000 + ebx*4], ecx
    invlpg [fs:edx]
    inc esi
    cmp esi, 10
    jb .l
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret

; #PF (vector 14): log {CR2, error code, ECX, EDI, frame EIP, frame EFLAGS} (32 bytes each),
; map the page (identity, P RW A) and return; a fault outside the scan pages or a ninth fault
; in one case fails the test
pf_handler:
    push eax
    push ebx
    mov ebx, [pf_n]
    cmp ebx, 8
    jae .bad
    shl ebx, 5
    mov eax, cr2
    mov [pf_log + ebx], eax
    mov eax, [esp+8]
    mov [pf_log + ebx + 4], eax
    mov [pf_log + ebx + 8], ecx
    mov [pf_log + ebx + 12], edi
    mov eax, [esp+12]
    mov [pf_log + ebx + 16], eax
    mov eax, [esp+20]
    mov [pf_log + ebx + 20], eax
    inc dword [pf_n]
    mov eax, cr2
    shr eax, 12
    cmp eax, 0x20
    jb .bad
    cmp eax, 0x28
    jb .ok
    cmp eax, 0x40
    je .ok
    cmp eax, 0x4F
    jne .bad
.ok:
    mov ebx, eax
    shl eax, 12
    or eax, 0x23
    mov [fs:0x1000 + ebx*4], eax
    and eax, 0xFFFFF000
    invlpg [fs:eax]
    pop ebx
    pop eax
    add esp, 4
    iretd
.bad:
    mov eax, 0x0E
    jmp unexp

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
    db 0x5A, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA
b0_1:
    db 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA
    db 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0x5A
e0_f0: dd 0x0000000E, 0x00021000, 0x00000018, 0x00021000
    dw 0xF
e0_g0: dd 0x00000000, f_ne1_a32, 0x00000881, 0x00000000
    dw 0x7
e0: dd 0x00000000, 0x00000000, 0x00021018, 0x00000881
    dw 0xF
e0_n: dd 0x00000001, 0x00000000, 0x00000000, 0x00000000
    dw 0xF
b1_0:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5A
b1_1:
    db 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C
e1_f0: dd 0x0000000E, 0x00023000, 0x00000005, 0x00022FFF
    dw 0xF
e1_g0: dd 0x00000000, f_e2_a32, 0x00000044, 0x00000000
    dw 0x7
e1: dd 0x00000000, 0x00000001, 0x00023007, 0x00000095
    dw 0xF
e1_n: dd 0x00000001, 0x00000000, 0x00000000, 0x00000000
    dw 0xF
b2_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91
    db 0x5A, 0x3C, 0x22, 0x91
b2_1:
    db 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
e2_f0: dd 0x0000000E, 0x00025FFC, 0x00000004, 0x00025FFC
    dw 0xF
e2_g0: dd 0x00000000, f_ne4_a32, 0x00000885, 0x00000000
    dw 0x7
e2: dd 0x00000000, 0x00000001, 0x00025FF0, 0x00000044
    dw 0xF
e2_n: dd 0x00000001, 0x00000000, 0x00000000, 0x00000000
    dw 0xF
b3_0:
    db 0x5B, 0x3C, 0x22, 0x11
b3_1:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
e3_f0: dd 0x0000000E, 0x00027000, 0x00000003, 0x00027000
    dw 0xF
e3_g0: dd 0x00000000, f_e4_a32, 0x00000895, 0x00000000
    dw 0x7
e3: dd 0x00000000, 0x00000000, 0x0002700C, 0x00000044
    dw 0xF
e3_n: dd 0x00000001, 0x00000000, 0x00000000, 0x00000000
    dw 0xF
b4_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C
b4_1:
    db 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
e4_f0: dd 0x0000000E, 0x00023FFE, 0x00000003, 0x00023FFE
    dw 0xF
e4_g0: dd 0x00000000, f_ne4_a32, 0x00000885, 0x00000000
    dw 0x7
e4: dd 0x00000000, 0x00000000, 0x00023FF2, 0x00000885
    dw 0xF
e4_n: dd 0x00000001, 0x00000000, 0x00000000, 0x00000000
    dw 0xF
b5_0:
    db 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0x5A
b5_1:
    db 0x5A, 0xDA, 0xDA, 0xDA, 0xDA
e5_f0: dd 0x0000000E, 0x00040000, 0xA5A50006, 0x5A5A0000
    dw 0xF
e5_g0: dd 0x00000000, f_ne1_a16, 0x00000881, 0x00000000
    dw 0x7
e5: dd 0x00000000, 0xA5A50000, 0x5A5A0006, 0x00000881
    dw 0xF
e5_n: dd 0x00000001, 0x00000000, 0x00000000, 0x00000000
    dw 0xF
b6_0:
    db 0x5A, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C, 0x5B, 0x3C
b6_1:
    db 0x5B, 0x3C, 0x5A, 0x3C, 0x5A, 0x3C
e6_f0: dd 0x0000000E, 0x0004FFFE, 0xA5A50002, 0x5A5AFFFE
    dw 0xF
e6_g0: dd 0x00000000, f_e2_a16, 0x00000044, 0x00000000
    dw 0x7
e6: dd 0x00000000, 0xA5A50000, 0x5A5AFFFA, 0x00000044
    dw 0xF
e6_n: dd 0x00000001, 0x00000000, 0x00000000, 0x00000000
    dw 0xF
b7_0:
    db 0x5A, 0xDA, 0xDA
b7_2:
    db 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0xDA, 0x5A
e7_f0: dd 0x0000000E, 0x00021000, 0x0000100E, 0x00021000
    dw 0xF
e7_g0: dd 0x00000000, f_ne1_a32, 0x00000881, 0x00000000
    dw 0x7
e7_f1: dd 0x0000000E, 0x00022000, 0x0000000E, 0x00022000
    dw 0xF
e7_g1: dd 0x00000000, f_ne1_a32, 0x00000881, 0x00000000
    dw 0x7
e7: dd 0x00000000, 0x00000000, 0x0002200E, 0x00000881
    dw 0xF
e7_n: dd 0x00000002, 0x00000000, 0x00000000, 0x00000000
    dw 0xF
b8_0:
    db 0x5B, 0x5A, 0x5A, 0x5A, 0x5A
b8_1:
    db 0x5B, 0x5A, 0x5A, 0x5A, 0x5B
e8_f0: dd 0x0000000E, 0x00025000, 0x00000004, 0x00025000
    dw 0xF
e8_g0: dd 0x00000000, f_e1_a32, 0x00000044, 0x00000000
    dw 0x7
e8: dd 0x00000000, 0x00000003, 0x00025001, 0x00000095
    dw 0xF
e8_n: dd 0x00000001, 0x00000000, 0x00000000, 0x00000000
    dw 0xF
b9_0:
    db 0x5A, 0x3C, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C, 0x5A, 0xBC
    db 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C
e9: dd 0x00000000, 0x00000003, 0x0002010C, 0x00000044
    dw 0xF
e9_n: dd 0x00000000, 0x00000000, 0x00000000, 0x00000000
    dw 0xF
b10_0:
    db 0x5B, 0x3C, 0x22, 0x11
b10_1:
    db 0x5B, 0x3C, 0x22, 0x11
e10: dd 0x00000000, 0x00000000, 0x00021000, 0x00000895
    dw 0xF
e10_n: dd 0x00000000, 0x00000000, 0x00000000, 0x00000000
    dw 0xF
b11_0:
    db 0x5A, 0xDA
b11_1:
    db 0x5A
e11: dd 0x00000000, 0x00000000, 0x00021000, 0x00000881
    dw 0xF
e11_n: dd 0x00000000, 0x00000000, 0x00000000, 0x00000000
    dw 0xF
b12_0:
    db 0x5A, 0x3C, 0x5A, 0xBC
b12_1:
    db 0x5A, 0xBC, 0x5A, 0xBC, 0x5A, 0x3C
e12_f0: dd 0x0000000E, 0x00021000, 0x00000002, 0x00021000
    dw 0xF
e12_g0: dd 0x00000000, f_ne2_a32, 0x00000885, 0x00000000
    dw 0x7
e12: dd 0x00000000, 0x00000000, 0x00021004, 0x00000885
    dw 0xF
e12_n: dd 0x00000001, 0x00000000, 0x00000000, 0x00000000
    dw 0xF
b13_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11, 0x5B, 0x3C, 0x22, 0x11
b13_1:
    db 0x5B, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C, 0x22, 0x11
e13_f0: dd 0x0000000E, 0x00040000, 0xA5A50002, 0x5A5A0000
    dw 0xF
e13_g0: dd 0x00000000, f_e4_a16, 0x00000044, 0x00000000
    dw 0x7
e13: dd 0x00000000, 0xA5A50000, 0x5A5A0008, 0x00000095
    dw 0xF
e13_n: dd 0x00000001, 0x00000000, 0x00000000, 0x00000000
    dw 0xF
b14_0:
    db 0x5A, 0x3C, 0x5A
b14_1:
    db 0xBC, 0x5A, 0xBC, 0x5A, 0x3C
e14_f0: dd 0x0000000E, 0x00021FFF, 0x00000002, 0x00021FFF
    dw 0xF
e14_g0: dd 0x00000000, f_ne2_a32, 0x00000895, 0x00000000
    dw 0x7
e14: dd 0x00000000, 0x00000000, 0x00022003, 0x00000885
    dw 0xF
e14_n: dd 0x00000001, 0x00000000, 0x00000000, 0x00000000
    dw 0xF
b15_0:
    db 0x5A, 0x3C, 0x22, 0x11, 0x5A, 0x3C
b15_1:
    db 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x91, 0x5A, 0x3C, 0x22, 0x11
e15_f0: dd 0x0000000E, 0x00023FFE, 0x00000002, 0x00023FFE
    dw 0xF
e15_g0: dd 0x00000000, f_ne4_a32, 0x00000895, 0x00000000
    dw 0x7
e15_f1: dd 0x0000000E, 0x00024000, 0x00000002, 0x00023FFE
    dw 0xF
e15_g1: dd 0x00000000, f_ne4_a32, 0x00000895, 0x00000000
    dw 0x7
e15: dd 0x00000000, 0x00000000, 0x00024006, 0x00000885
    dw 0xF
e15_n: dd 0x00000002, 0x00000000, 0x00000000, 0x00000000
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
    dw pf_handler, 0x0008, 0x8E00, 0x0000   ; vector 0Eh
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
    dq 0x00CF93040000FFFF   ; 20: data, base 40000h, 4 GB (16-bit address wrap)
gdt_end:
gdt_desc:
    dw gdt_end - gdt - 1
    dd gdt + 0x00010000

align 4
page_list: dw 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x40, 0x4F
align 4
mism:      dd 0
pf_n:      dd 0
pf_log:    times 8*8 dd 0
e_end: dd 0x0000FFFF, 0x00000000, 0x00000000, 0x00000000
    dw 0x0
