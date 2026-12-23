; p2i_callm_pm.asm - P2i Lab: CALL r/m and JMP r/m with a memory operand (FF /2, FF /4) in
; protected mode with paging, at ring 3 (lot r1, change "callm", edit_r1_callm.py, timing study
; 6 cj-1)
;
; The microcode of CALL [m] and JMP [m] now restarts the prefetch straight from OPR_R (bus code
; PREF_OPR) and CALL [m] forms its stack address in the read's resolve word: CALL [m] 10 -> 7
; core cycles under paging (the push posts through the sidecar), JMP [m] 8 -> 7. This program
; runs the 32-bit and 16-bit operand forms, a 32-bit target above 64K, the TLB and dirty-bit
; cases of the push and of the pointer, and every fault the instruction can take, and sends what
; it sees to port E4 so that base7 and the changed core can be compared word for word; nothing
; sent to E4 depends on timing. The timing loop's cycle count goes to port 80h (not compared).
;   CALL case 2xx / 30x: case, return address seen by the callee, bytes pushed, callee runs (1)
;   JMP case 25x / 30x: case, ESP before - ESP at the target (0), target runs (1)
;   PTE case 3F1 / 3F2: case, the stack page's PTE after its first push (D and A set: 67h low)
;   fault case 31x: case, vector, fault count (1), error code, saved EIP - the instruction (0),
;       saved ESP - ESP before (0: nothing pushed), CR2, the push slot below ESP at the fault
;       (5A5A5A5Ah: nothing written), then runs of the target after the restart, its return
;       address and the bytes pushed
;   318 (target beyond the CS limit): class (1: #GP on the CALL, ESP as before it, as a 486 and a
;       real i5 do; 2: #GP at the target's issue after the push, what this core did until December
;       2026), fault count, error code, saved EIP, saved ESP - ESP before
;   end 7FF: error count, first failing case
; Judged here (Intel486 PRM: CALL / JMP near absolute indirect; Protected-mode exceptions #GP(0)
; for a memory operand beyond the segment limit, #SS(0) for a stack beyond its limit, #PF(fault
; code); 4.5 Page fault error code: bit 0 P, bit 1 W/R, bit 2 U/S; a faulting instruction is
; restarted with nothing changed; the processor sets D in the PTE of the page written):
;   201 [disp32]   202 [EBX] across a dword   203 [EBX] across a line   204 [EBP+8] (SS)
;   205 [ESI+EAX*4]   206 [CS:disp32]   207 target at offset 12000h (above 64K)
;   208 66: 16-bit operand (pushes IP)   209 66: pointer across a dword   20A pointer stored just
;   before   20B cold pointer   20C pointer in the push's slot [ESP-4]   20D ESP = 2 mod 4
;   20E nested
;   251-257 JMP: the same forms, 257 target above 64K
;   301 stack PTE clean (D = 0) and out of the TLB: the push takes the paging path and sets D
;   302 stack page out of the TLB   303 / 304 pointer page out of the TLB (CALL / JMP)
;   311 / 312 #PF on the pointer (page not present), CALL / JMP
;   313 #PF on a pointer across a page boundary (the second page not present; CR2 reported only)
;   314 #PF on the push (stack page not present)   315 #PF on the push (read-only page at CPL 3)
;   316 #SS on the push (ESP = 2 in a stack segment of limit FFFh)
;   317 #GP on the pointer (a dword at FFEh in a data segment of limit FFFh)
;   318 the target beyond the code segment's limit (see above)
; Status port E0: 01 when the error count is 0 (computed), FFh otherwise.

BITS 32
ORG 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
TIME_PORT   equ 0x80
CYCLE_PORT  equ 0xFC
CODE_BASE   equ 0x00010000
PTE_BASE    equ 0x00001000          ; the bench's page table for linear 0-4 MB
USTK        equ 0x00030000          ; ring-3 stack page (ESP starts at USTK + F00h)
SSPG        equ 0x00031000          ; base of the small stack segment (316)
USTK3       equ 0x00032000          ; stack page of the push faults (314, 315)
PTRPG       equ 0x00034000          ; pointer page (303, 304, 311, 312)
XPG         equ 0x00036000          ; a pointer across XPG + 1000h (313)
KSTK_TOP    equ 0x0003A000          ; ring-0 stack
DSPG        equ 0x0003C000          ; base of the small data segment (317)
SENT        equ 0x5A5A5A5A
PERF_N      equ 200
IDT_N       equ 0x31

SEL_CODE0   equ 0x08
SEL_DATA0   equ 0x10
SEL_CODE3   equ 0x18
SEL_DATA3   equ 0x20
SEL_TSS     equ 0x28
SEL_SSMALL3 equ 0x30
SEL_DSMALL3 equ 0x38
SEL_CODE3L  equ 0x40
SEL_CODE3_R3  equ SEL_CODE3 | 3
SEL_CODE3L_R3 equ SEL_CODE3L | 3

%define V(x) (CODE_BASE + (x))
%define PTE_OF(x) (PTE_BASE + ((x) >> 12) * 4)

%macro SETV 2
    mov dword [V(%1)], %2
%endmacro
%macro O16CALLM 1                   ; 66 FF /2 [disp32]: CALL with a 16-bit operand
    db 0x66, 0xFF, 0x15
    dd %1
%endmacro
%macro O16JMPM 1                    ; 66 FF /4 [disp32]
    db 0x66, 0xFF, 0x25
    dd %1
%endmacro
%macro O16RET 0                     ; 66 C3: RET that pops IP
    db 0x66, 0xC3
%endmacro

%macro CALLCASE 3+                  ; %1 case, %2 bytes pushed, %3 the CALL
    SETV case_id, %1
    SETV exp_delta, %2
    SETV exp_ret, %%r
    SETV ret_seen, 0xDEADDEAD
    SETV sp_seen, 0xDEADDEAD
    SETV hit, 0
    mov [V(sp_before)], esp
    %3
%%r:
    mov [V(sp_after)], esp
    call report_call
%endmacro

%macro JMPCASE 2+                   ; %1 case, %2 the JMP
    SETV case_id, %1
    SETV back, %%r
    SETV sp_seen, 0xDEADDEAD
    SETV hit, 0
    mov [V(sp_before)], esp
    %2
    jmp fell_through
%%r:
    mov [V(sp_after)], esp
    call report_jmp
%endmacro

%macro INVLPG3 1                    ; ring 3: INVLPG through INT 30h
    mov eax, %1
    int 0x30
%endmacro

; ---------------------------------------------------------------- descriptor tables
align 8
gdt:
    dq 0
    dq 0x00cf9b010000ffff           ; 08: ring 0 code, base 10000h
    dq 0x00cf93000000ffff           ; 10: ring 0 data, base 0
    dq 0x00cffb010000ffff           ; 18: ring 3 code, base 10000h
    dq 0x00cff3000000ffff           ; 20: ring 3 data, base 0
    dw 0x0067                       ; 28: 386 TSS, base 10000h + tss
    dw tss
    db 0x01
    db 0x89
    db 0x00
    db 0x00
    dw 0x0FFF                       ; 30: ring 3 stack, base 31000h, limit FFFh, B = 1
    dw SSPG & 0xFFFF
    db (SSPG >> 16) & 0xFF
    db 0xF3
    db 0x40
    db 0x00
    dw 0x0FFF                       ; 38: ring 3 data, base 3C000h, limit FFFh
    dw DSPG & 0xFFFF
    db (DSPG >> 16) & 0xFF
    db 0xF3
    db 0x40
    db 0x00
    dw 0xBFFF                       ; 40: ring 3 code, base 10000h, limit BFFFh, D = 1
    dw 0x0000
    db 0x01
    db 0xFB
    db 0x40
    db 0x00
gdt_end:
gdt_desc:
    dw gdt_end - gdt - 1
    dd CODE_BASE + gdt
idt_desc:
    dw IDT_N * 8 - 1
    dd CODE_BASE + idt
align 4
tss:
    dd 0
    dd KSTK_TOP                     ; ESP0
    dd SEL_DATA0                    ; SS0
    times 23 dd 0

times 0x200 - ($ - $$) db 0x90
start:                              ; ring 0, paging on (the bench's identity map, user RW)
    cli
    lgdt [cs:gdt_desc]
    mov ax, SEL_DATA0
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov esp, KSTK_TOP
    mov edi, V(idt)                 ; every vector to "unexpected", then the four used
    mov ecx, IDT_N
idt_fill:
    mov eax, unexpected
    mov [edi], ax
    mov word [edi + 2], SEL_CODE0
    mov word [edi + 4], 0x8E00
    shr eax, 16
    mov [edi + 6], ax
    add edi, 8
    dec ecx
    jnz idt_fill
%macro GATE 3                       ; vector, handler, attributes (8E00h: interrupt gate, EE00h: DPL 3)
    mov eax, %2
    mov [V(idt + %1 * 8)], ax
    mov word [V(idt + %1 * 8 + 2)], SEL_CODE0
    mov word [V(idt + %1 * 8 + 4)], %3
    shr eax, 16
    mov [V(idt + %1 * 8 + 6)], ax
%endmacro
    GATE 12, ss_handler, 0x8E00
    GATE 13, gp_handler, 0x8E00
    GATE 14, pf_handler, 0x8E00
    GATE 0x30, svc_invlpg, 0xEE00
    lidt [cs:idt_desc]
    mov ax, SEL_TSS
    ltr ax
    mov dword [PTRPG + 0x10], callee32
    mov dword [PTRPG + 0x14], jt32
    push dword SEL_DATA3 | 3        ; SS3
    push dword USTK + 0xF00         ; ESP3
    push dword 0x00003002           ; EFLAGS: IOPL 3, IF 0
    push dword SEL_CODE3 | 3
    push dword ring3
    iretd

ring3:
    mov ax, SEL_DATA3 | 3
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    SETV errors, 0
    SETV first_bad, 0
    SETV f_resume, unexpected3
    SETV pf_pte, V(pf_dummy)
    SETV pf_lin, V(pf_dummy)

    ; ---------------------------------------------------------------- CALL [m]
    CALLCASE 0x201, 4, call [V(p_a)]
    mov ebx, V(p_x3)
    CALLCASE 0x202, 4, call [ebx]
    mov ebx, V(p_l15)
    CALLCASE 0x203, 4, call [ebx]
    lea ebp, [V(p_a) - 8]
    CALLCASE 0x204, 4, call [ebp + 8]
    mov esi, V(p_a) - 12
    mov eax, 3
    CALLCASE 0x205, 4, call [esi + eax*4]
    CALLCASE 0x206, 4, call [cs:p_a]
    CALLCASE 0x207, 4, call [V(p_hi)]
    CALLCASE 0x208, 2, O16CALLM V(p16_a)
    CALLCASE 0x209, 2, O16CALLM V(p16_x3)
    SETV p_fresh, callee32
    CALLCASE 0x20A, 4, call [V(p_fresh)]
    CALLCASE 0x20B, 4, call [V(p_cold)]
    mov dword [esp - 4], callee32   ; the slot the push writes: read before written
    CALLCASE 0x20C, 4, call [esp - 4]
    mov [V(save_esp)], esp
    sub esp, 2                      ; ESP = 2 mod 4: the pushed dword crosses a dword
    CALLCASE 0x20D, 4, call [V(p_a)]
    mov esp, [V(save_esp)]
    CALLCASE 0x20E, 4, call [V(p_nest1)]

    ; ---------------------------------------------------------------- JMP [m]
    JMPCASE 0x251, jmp [V(pj_a)]
    mov ebx, V(pj_x3)
    JMPCASE 0x252, jmp [ebx]
    JMPCASE 0x253, jmp [cs:pj_a]
    mov esi, V(pj_a) - 12
    mov eax, 3
    JMPCASE 0x254, jmp [esi + eax*4]
    JMPCASE 0x255, O16JMPM V(pj16_a)
    JMPCASE 0x256, jmp [V(pj_cold)]
    JMPCASE 0x257, jmp [V(pj_hi)]

    ; ---------------------------------------------------------------- TLB and dirty bit
    and dword [PTE_OF(USTK)], ~0x40 ; the stack page clean (D = 0) and out of the TLB
    INVLPG3 USTK
    CALLCASE 0x301, 4, call [V(p_a)]
    mov eax, 0x3F1
    out DATA_PORT, eax
    mov eax, [PTE_OF(USTK)]
    out DATA_PORT, eax
    and eax, 0x60
    cmp eax, 0x60                   ; D and A set by the push
    je pte1_ok
    SETV case_id, 0x3F1
    call note_bad
pte1_ok:
    INVLPG3 USTK                    ; dirty, out of the TLB
    CALLCASE 0x302, 4, call [V(p_a)]
    INVLPG3 PTRPG
    CALLCASE 0x303, 4, call [PTRPG + 0x10]
    INVLPG3 PTRPG
    JMPCASE 0x304, jmp [PTRPG + 0x14]

    ; ---------------------------------------------------------------- 311: #PF on the pointer
    call fclear
    SETV case_id, 0x311
    SETV exp_vec, 14
    SETV exp_err, 4                 ; U, read, not present
    SETV exp_cr2, PTRPG + 0x10
    SETV slot_ok, 1
    SETV exp_hit, 1
    SETV exp_delta, 4
    SETV exp_ret, f311_ret
    SETV pf_pte, PTE_OF(PTRPG)
    SETV pf_lin, PTRPG
    SETV pf_fix, 1
    SETV f_at, f311_at
    and dword [PTE_OF(PTRPG)], ~1
    INVLPG3 PTRPG
    mov dword [esp - 4], SENT
    mov [V(sp_before)], esp
    mov [V(sp_restart)], esp
f311_at:
    call [PTRPG + 0x10]
f311_ret:
    mov [V(sp_after)], esp
    call report_fault

    ; ---------------------------------------------------------------- 312: the same for JMP
    call fclear
    SETV case_id, 0x312
    SETV exp_vec, 14
    SETV exp_err, 4
    SETV exp_cr2, PTRPG + 0x14
    SETV slot_ok, 1
    SETV exp_hit, 1
    SETV exp_delta, 0
    SETV exp_ret, 0
    SETV pf_pte, PTE_OF(PTRPG)
    SETV pf_lin, PTRPG
    SETV pf_fix, 1
    SETV f_at, f312_at
    SETV back, f312_ret
    and dword [PTE_OF(PTRPG)], ~1
    INVLPG3 PTRPG
    mov dword [esp - 4], SENT
    mov [V(sp_before)], esp
    mov [V(sp_restart)], esp
f312_at:
    jmp [PTRPG + 0x14]
f312_ret:
    mov [V(sp_after)], esp
    call report_fault

    ; ---------------------------------------------------------------- 313: across a page
    call fclear
    mov eax, callee32
    mov [XPG + 0xFFE], eax          ; two bytes in XPG, two in XPG + 1000h
    SETV case_id, 0x313
    SETV exp_vec, 14
    SETV exp_err, 4
    SETV exp_cr2, 0xFFFFFFFF        ; reported, not judged
    SETV slot_ok, 1
    SETV exp_hit, 1
    SETV exp_delta, 4
    SETV exp_ret, f313_ret
    SETV pf_pte, PTE_OF(XPG + 0x1000)
    SETV pf_lin, XPG + 0x1000
    SETV pf_fix, 1
    SETV f_at, f313_at
    and dword [PTE_OF(XPG + 0x1000)], ~1
    INVLPG3 XPG + 0x1000
    mov dword [esp - 4], SENT
    mov [V(sp_before)], esp
    mov [V(sp_restart)], esp
f313_at:
    call [XPG + 0xFFE]
f313_ret:
    mov [V(sp_after)], esp
    call report_fault

    ; ---------------------------------------------------------------- 314: #PF on the push
    call fclear
    SETV case_id, 0x314
    SETV exp_vec, 14
    SETV exp_err, 6                 ; U, write, not present
    SETV exp_cr2, USTK3 + 0x800 - 4
    SETV slot_ok, 0
    SETV exp_hit, 1
    SETV exp_delta, 4
    SETV exp_ret, f314_ret
    SETV pf_pte, PTE_OF(USTK3)
    SETV pf_lin, USTK3
    SETV pf_fix, 1
    SETV f_at, f314_at
    and dword [PTE_OF(USTK3)], ~1
    INVLPG3 USTK3
    mov [V(save_esp)], esp
    mov esp, USTK3 + 0x800
    mov [V(sp_before)], esp
    mov [V(sp_restart)], esp
f314_at:
    call [V(p_a)]
f314_ret:
    mov [V(sp_after)], esp
    mov esp, [V(save_esp)]
    call report_fault
    mov eax, 0x3F2
    out DATA_PORT, eax
    mov eax, [PTE_OF(USTK3)]
    out DATA_PORT, eax
    and eax, 0x60
    cmp eax, 0x60
    je pte2_ok
    SETV case_id, 0x3F2
    call note_bad
pte2_ok:

    ; ---------------------------------------------------------------- 315: read-only stack page
    call fclear
    SETV case_id, 0x315
    SETV exp_vec, 14
    SETV exp_err, 7                 ; U, write, present
    SETV exp_cr2, USTK3 + 0x800 - 4
    SETV slot_ok, 0
    SETV exp_hit, 1
    SETV exp_delta, 4
    SETV exp_ret, f315_ret
    SETV pf_pte, PTE_OF(USTK3)
    SETV pf_lin, USTK3
    SETV pf_fix, 2
    SETV f_at, f315_at
    and dword [PTE_OF(USTK3)], ~2
    INVLPG3 USTK3
    mov [V(save_esp)], esp
    mov esp, USTK3 + 0x800
    mov [V(sp_before)], esp
    mov [V(sp_restart)], esp
f315_at:
    call [V(p_a)]
f315_ret:
    mov [V(sp_after)], esp
    mov esp, [V(save_esp)]
    call report_fault

    ; ---------------------------------------------------------------- 316: #SS on the push
    call fclear
    SETV case_id, 0x316
    SETV exp_vec, 12
    SETV exp_err, 0
    SETV exp_cr2, 0xFFFFFFFF
    SETV slot_ok, 0
    SETV exp_hit, 1
    SETV exp_delta, 4
    SETV exp_ret, f316_ret
    SETV f_newesp, 0x800            ; the handler resumes with ESP = 800h
    SETV f_at, f316_at
    mov [V(save_esp)], esp
    mov ax, SEL_SSMALL3 | 3
    mov ss, ax
    mov esp, 2                      ; the dword pushed at FFFFFFFEh is beyond the limit
    mov [V(sp_before)], esp
    SETV sp_restart, 0x800
f316_at:
    call [V(p_a)]
f316_ret:
    mov [V(sp_after)], esp
    mov ax, SEL_DATA3 | 3
    mov ss, ax
    mov esp, [V(save_esp)]
    SETV f_newesp, 0
    call report_fault

    ; ---------------------------------------------------------------- 317: #GP on the pointer
    call fclear
    SETV case_id, 0x317
    SETV exp_vec, 13
    SETV exp_err, 0
    SETV exp_cr2, 0xFFFFFFFF
    SETV slot_ok, 1
    SETV exp_hit, 0
    SETV exp_delta, 0
    SETV exp_ret, 0
    SETV f_resume, f317_ret
    SETV f_at, f317_at
    mov ax, SEL_DSMALL3 | 3
    mov fs, ax
    mov dword [esp - 4], SENT
    mov [V(sp_before)], esp
    mov [V(sp_restart)], esp
f317_at:
    call [fs:0xFFE]                 ; a dword at FFEh: its last two bytes beyond the limit
f317_ret:
    mov [V(sp_after)], esp
    SETV f_resume, unexpected3
    mov ax, SEL_DATA3 | 3
    mov fs, ax
    call report_fault

    ; ---------------------------------------------------------------- 318: target beyond CS limit
    call fclear
    SETV case_id, 0x318
    SETV f_resume, lim_back
    SETV f_newcs, SEL_CODE3_R3
    jmp SEL_CODE3L_R3:lim_entry     ; the code segment of limit BFFFh (same privilege)
lim_entry:
    mov dword [esp - 4], SENT
    mov [V(sp_before)], esp
lim_at:
    call [V(p_lim)]                 ; target C100h: beyond the limit
lim_ret:
    jmp fell_through
lim_back:                           ; back in the flat code segment, ESP as before the CALL
    SETV f_newcs, 0
    SETV f_resume, unexpected3
    xor ecx, ecx                    ; class 0: neither behaviour
    cmp dword [V(f_eip)], lim_at
    jne lim_c2
    mov eax, [V(f_esp)]
    cmp eax, [V(sp_before)]
    jne lim_c2
    mov ecx, 1                      ; #GP on the CALL, ESP as before (Intel486 PRM); the address may stand below ESP (i5)
    jmp lim_class
lim_c2:
    cmp dword [V(f_eip)], lim_target
    jne lim_class
    mov eax, [V(sp_before)]
    sub eax, 4
    cmp eax, [V(f_esp)]
    jne lim_class
    cmp dword [V(f_top)], lim_ret
    jne lim_class
    mov ecx, 2                      ; #GP at the target's issue after the push (z486)
lim_class:
    mov eax, 0x318
    out DATA_PORT, eax
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, [V(f_count)]
    out DATA_PORT, eax
    mov eax, [V(f_err)]
    out DATA_PORT, eax
    mov eax, [V(f_eip)]
    out DATA_PORT, eax
    mov eax, [V(f_esp)]
    sub eax, [V(sp_before)]
    out DATA_PORT, eax
    cmp ecx, 0
    je lim_bad
    cmp dword [V(f_count)], 1
    jne lim_bad
    cmp dword [V(f_vec)], 13
    jne lim_bad
    cmp dword [V(f_err)], 0
    je lim_ok
lim_bad:
    SETV case_id, 0x318
    call note_bad
lim_ok:
    cmp esp, [V(sp_before)]
    je lim_sp_ok
    SETV case_id, 0x319
    call note_bad
lim_sp_ok:

    ; ---------------------------------------------------------------- timing (not compared)
    in eax, CYCLE_PORT
    mov [V(t0)], eax
    mov ecx, PERF_N
perf_l:
    call [V(p_ret)]
    call [V(p_ret)]
    call [V(p_ret)]
    call [V(p_ret)]
    jmp [V(p_pj1)]
perf_back:
    dec ecx
    jnz perf_l
    in eax, CYCLE_PORT
    sub eax, [V(t0)]
    out TIME_PORT, eax              ; PERF_N x (4 CALL [m] + 4 RET + 4 JMP [m] + DEC + JNZ)

    ; ---------------------------------------------------------------- end
    mov eax, 0x7FF
    out DATA_PORT, eax
    mov eax, [V(errors)]
    out DATA_PORT, eax
    mov eax, [V(first_bad)]
    out DATA_PORT, eax
    mov eax, [V(errors)]
    neg eax                         ; CF = 1 unless EAX was 0
    sbb al, al
    or al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

fell_through:
    mov eax, [V(case_id)]
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

unexpected3:                        ; ring 3: a fault resumed where no case expected it
    mov eax, 0xEEEE0003
    out DATA_PORT, eax
    mov eax, [V(case_id)]
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

; ---------------------------------------------------------------- targets
callee32:
    mov [V(sp_seen)], esp
    mov eax, [esp]
    mov [V(ret_seen)], eax
    inc dword [V(hit)]
    ret

callee16:                           ; reached by a 16-bit operand CALL: a word was pushed
    mov [V(sp_seen)], esp
    movzx eax, word [esp]
    mov [V(ret_seen)], eax
    inc dword [V(hit)]
    O16RET

jt32:
    mov [V(sp_seen)], esp
    inc dword [V(hit)]
    jmp [V(back)]

nest1:
    mov [V(sp_seen)], esp
    mov eax, [esp]
    mov [V(ret_seen)], eax
    inc dword [V(hit)]
    call [V(p_nest2)]
    call [V(p_retonly)]
    jmp [V(p_retonly)]
nest2:
    jmp [V(p_retonly)]
retonly:
    ret

pj1: jmp [V(p_pj2)]
pj2: jmp [V(p_pj3)]
pj3: jmp [V(p_pjb)]

; ---------------------------------------------------------------- reports
report_call:
    push eax
    mov eax, [V(case_id)]
    out DATA_PORT, eax
    mov eax, [V(ret_seen)]
    out DATA_PORT, eax
    mov eax, [V(sp_before)]
    sub eax, [V(sp_seen)]
    out DATA_PORT, eax
    mov eax, [V(hit)]
    out DATA_PORT, eax
    mov eax, [V(ret_seen)]
    cmp eax, [V(exp_ret)]
    jne rc_bad
    mov eax, [V(sp_before)]
    sub eax, [V(sp_seen)]
    cmp eax, [V(exp_delta)]
    jne rc_bad
    cmp dword [V(hit)], 1
    jne rc_bad
    mov eax, [V(sp_after)]
    cmp eax, [V(sp_before)]
    je rc_ok
rc_bad:
    call note_bad
rc_ok:
    pop eax
    ret

report_jmp:
    push eax
    mov eax, [V(case_id)]
    out DATA_PORT, eax
    mov eax, [V(sp_before)]
    sub eax, [V(sp_seen)]
    out DATA_PORT, eax
    mov eax, [V(hit)]
    out DATA_PORT, eax
    cmp dword [V(hit)], 1
    jne rj_bad
    mov eax, [V(sp_seen)]
    cmp eax, [V(sp_before)]
    jne rj_bad
    mov eax, [V(sp_after)]
    cmp eax, [V(sp_before)]
    je rj_ok
rj_bad:
    call note_bad
rj_ok:
    pop eax
    ret

report_fault:
    push eax
    mov eax, [V(case_id)]
    out DATA_PORT, eax
    mov eax, [V(f_vec)]
    out DATA_PORT, eax
    mov eax, [V(f_count)]
    out DATA_PORT, eax
    mov eax, [V(f_err)]
    out DATA_PORT, eax
    mov eax, [V(f_eip)]
    sub eax, [V(f_at)]
    out DATA_PORT, eax
    mov eax, [V(f_esp)]
    sub eax, [V(sp_before)]
    out DATA_PORT, eax
    mov eax, [V(f_cr2)]
    out DATA_PORT, eax
    mov eax, [V(f_slot)]
    out DATA_PORT, eax
    mov eax, [V(hit)]
    out DATA_PORT, eax
    mov eax, [V(ret_seen)]
    out DATA_PORT, eax
    mov eax, [V(sp_restart)]
    sub eax, [V(sp_seen)]
    out DATA_PORT, eax
    cmp dword [V(f_count)], 1
    jne rf_bad
    mov eax, [V(f_vec)]
    cmp eax, [V(exp_vec)]
    jne rf_bad
    mov eax, [V(f_err)]
    cmp eax, [V(exp_err)]
    jne rf_bad
    mov eax, [V(f_eip)]
    cmp eax, [V(f_at)]
    jne rf_bad
    mov eax, [V(f_esp)]
    cmp eax, [V(sp_before)]
    jne rf_bad
    cmp dword [V(exp_cr2)], 0xFFFFFFFF
    je rf_cr2_ok
    mov eax, [V(f_cr2)]
    cmp eax, [V(exp_cr2)]
    jne rf_bad
rf_cr2_ok:
    cmp dword [V(slot_ok)], 0
    je rf_slot_ok
    cmp dword [V(f_slot)], SENT
    jne rf_bad
rf_slot_ok:
    mov eax, [V(hit)]
    cmp eax, [V(exp_hit)]
    jne rf_bad
    cmp dword [V(exp_hit)], 0
    je rf_after
    cmp dword [V(exp_ret)], 0
    je rf_noret
    mov eax, [V(ret_seen)]
    cmp eax, [V(exp_ret)]
    jne rf_bad
rf_noret:
    mov eax, [V(sp_restart)]
    sub eax, [V(sp_seen)]
    cmp eax, [V(exp_delta)]
    jne rf_bad
rf_after:
    mov eax, [V(sp_after)]
    cmp eax, [V(sp_restart)]
    je rf_ok
rf_bad:
    call note_bad
rf_ok:
    pop eax
    ret

fclear:                             ; before a fault case
    SETV f_count, 0
    SETV f_vec, 0
    SETV f_err, 0xDEADDEAD
    SETV f_eip, 0xDEADDEAD
    SETV f_esp, 0xDEADDEAD
    SETV f_cr2, 0xDEADDEAD
    SETV f_slot, 0xDEADDEAD
    SETV f_top, 0xDEADDEAD
    SETV hit, 0
    SETV ret_seen, 0xDEADDEAD
    SETV sp_seen, 0xDEADDEAD
    ret

note_bad:
    inc dword [V(errors)]
    cmp dword [V(first_bad)], 0
    jne nb_r
    push eax
    mov eax, [V(case_id)]
    mov [V(first_bad)], eax
    pop eax
nb_r:
    ret

; ---------------------------------------------------------------- ring 0
; Frames (from ring 3): error code, EIP, CS, EFLAGS, ESP3, SS3. Each handler saves EAX, EBX, DS.
%macro FREC 1                       ; %1 vector: record the frame (DS = ring-0 data)
    inc dword [V(f_count)]
    cmp dword [V(f_count)], 4
    jae fatal0
    mov dword [V(f_vec)], %1
    mov eax, [esp + 12]
    mov [V(f_err)], eax
    mov eax, [esp + 16]
    mov [V(f_eip)], eax
    mov eax, [esp + 28]
    mov [V(f_esp)], eax
%endmacro

pf_handler:
    push eax
    push ebx
    push ds
    mov ax, SEL_DATA0
    mov ds, ax
    FREC 14
    mov eax, cr2
    mov [V(f_cr2)], eax
    cmp dword [V(slot_ok)], 0       ; the push slot, read only when its page is present
    je pf_noslot
    mov eax, [V(f_esp)]
    mov eax, [eax - 4]
    mov [V(f_slot)], eax
pf_noslot:
    mov ebx, [V(pf_pte)]            ; repair the page
    mov eax, [V(pf_fix)]
    or [ebx], eax
    mov eax, [V(f_cr2)]
    invlpg [eax]
    mov eax, [V(pf_lin)]            ; and the repaired page (CR2 may name the other page of a
    invlpg [eax]                    ; split access)
    pop ds
    pop ebx
    pop eax
    add esp, 4
    iretd

ss_handler:
    push eax
    push ebx
    push ds
    mov ax, SEL_DATA0
    mov ds, ax
    FREC 12
    mov eax, [V(f_newesp)]
    cmp eax, 0
    je ss_keep
    mov [esp + 28], eax             ; resume with this ESP3
ss_keep:
    pop ds
    pop ebx
    pop eax
    add esp, 4
    iretd

gp_handler:                         ; the cases' stacks are flat: ESP3 is linear
    push eax
    push ebx
    push ds
    mov ax, SEL_DATA0
    mov ds, ax
    FREC 13
    mov eax, [V(f_esp)]
    mov ebx, [eax]
    mov [V(f_top)], ebx             ; the dword at ESP3 (a pushed return address?)
    mov eax, [V(sp_before)]
    mov ebx, [eax - 4]
    mov [V(f_slot)], ebx            ; the push slot below the ESP before the instruction
    mov eax, [V(f_resume)]
    mov [esp + 16], eax             ; resume EIP
    mov eax, [V(f_newcs)]
    cmp eax, 0
    je gp_keep
    mov [esp + 20], eax             ; resume CS
    mov eax, [V(sp_before)]
    mov [esp + 28], eax             ; and ESP3 as before the instruction
gp_keep:
    pop ds
    pop ebx
    pop eax
    add esp, 4
    iretd

svc_invlpg:                         ; INT 30h from ring 3: INVLPG [EAX]
    invlpg [eax]
    iretd

unexpected:                         ; any other vector
    mov eax, 0xEEEE0000
    out DATA_PORT, eax
    mov eax, [esp]
    out DATA_PORT, eax
    mov eax, [esp + 4]
    out DATA_PORT, eax
fatal0:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

; ---------------------------------------------------------------- data
align 64
%macro PUTD 2
    times (ptrs - $$) + %1 - ($ - $$) db 0
    dd %2
%endmacro
%macro PUTW 2
    times (ptrs - $$) + %1 - ($ - $$) db 0
    dw %2
%endmacro
ptrs:
    PUTD 0x00, callee32             ; p_a
    PUTD 0x0E, callee32             ; p_x3     across a dword (0E-11h)
    PUTD 0x1D, callee32             ; p_l15    across a 16-byte line (1D-20h)
    PUTW 0x24, callee16             ; p16_a
    PUTW 0x2B, callee16             ; p16_x3   across a dword
    PUTD 0x30, hi_fn                ; p_hi     offset 12000h
    PUTD 0x40, jt32                 ; pj_a
    PUTD 0x4E, jt32                 ; pj_x3
    PUTW 0x54, jt32                 ; pj16_a
    PUTD 0x58, hi_jt                ; pj_hi
    PUTD 0x5C, lim_target           ; p_lim
    times (ptrs - $$) + 0x80 - ($ - $$) db 0
p_a     equ ptrs + 0x00
p_x3    equ ptrs + 0x0E
p_l15   equ ptrs + 0x1D
p16_a   equ ptrs + 0x24
p16_x3  equ ptrs + 0x2B
p_hi    equ ptrs + 0x30
pj_a    equ ptrs + 0x40
pj_x3   equ ptrs + 0x4E
pj16_a  equ ptrs + 0x54
pj_hi   equ ptrs + 0x58
p_lim   equ ptrs + 0x5C

align 16
p_fresh:    dd 0
p_nest1:    dd nest1
p_nest2:    dd nest2
p_retonly:  dd retonly
p_ret:      dd retonly
p_pj1:      dd pj1
p_pj2:      dd pj2
p_pj3:      dd pj3
p_pjb:      dd perf_back

align 16
case_id:    dd 0
exp_delta:  dd 0
exp_ret:    dd 0
ret_seen:   dd 0
sp_seen:    dd 0
sp_before:  dd 0
sp_after:   dd 0
sp_restart: dd 0
hit:        dd 0
back:       dd 0
errors:     dd 0
first_bad:  dd 0
save_esp:   dd 0
exp_vec:    dd 0
exp_err:    dd 0
exp_cr2:    dd 0
exp_hit:    dd 0
slot_ok:    dd 0
f_count:    dd 0
f_vec:      dd 0
f_err:      dd 0
f_eip:      dd 0
f_esp:      dd 0
f_cr2:      dd 0
f_slot:     dd 0
f_top:      dd 0
f_at:       dd 0
f_resume:   dd 0
f_newcs:    dd 0
f_newesp:   dd 0
pf_pte:     dd 0
pf_fix:     dd 0
pf_lin:     dd 0
pf_dummy:   dd 0
t0:         dd 0

align 8
idt:
    times IDT_N * 8 db 0

align 64
p_cold:     dd callee32             ; cold pointers, each in a 64-byte block of its own
    times 60 db 0
pj_cold:    dd jt32
    times 60 db 0

; ---------------------------------------------------------------- beyond the limit BFFFh of 40h
times 0xC100 - ($ - $$) db 0
lim_target:
    jmp fell_through                ; never runs: the target is beyond the limit

; ---------------------------------------------------------------- above 64K
times 0x12000 - ($ - $$) db 0
hi_fn:
    jmp callee32
times 0x12010 - ($ - $$) db 0x90
hi_jt:
    jmp jt32
times 0x12040 - ($ - $$) db 0x90
