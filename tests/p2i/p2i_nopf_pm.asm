; p2i_nopf_pm.asm - P2i Lab: CALL / JMP r/m (FF /2, /3, /4, /5) in protected mode with paging,
; CPL 0 and CPL 3, 32-bit code (lot r1, change "nopf", edit_r1_nopf.py, timing study 6 cj-6)
;
; The changed core stops the sequential prefetch from the issue of FF /2-/5 to its flush. Here the
; protected-mode forms and every page-fault case around them must behave as on base7: nothing sent
; to E4 depends on timing (32-bit OUTs), cycle counts go to port 80h (not compared).
; Judged here (Intel486 PRM: CALL / JMP; 2.3: a prefetch fault is reported only if an instruction
; containing a faulting byte executes, prefetched instructions are discarded at a jump; chapter 9:
; #GP(0) null selector, #GP(selector) not a code segment, #NP(selector), #PF error code bits P,
; W/R, U/S, CR2; a faulting instruction is restarted with nothing changed):
;   1xx near CALL / JMP: case, return seen - expected, bytes pushed, run count, ESP after - before
;   2xx far CALL / JMP (same CS, CS 28h with base +16, call gates 30h / 48h, 16-bit operand):
;       case, return EIP - expected, bytes pushed, run count, ESP after - before, pushed CS - 08h,
;       CS at the target - expected; then the high word of the pushed CS slot (reported only)
;   3xx faults of far forms and #UD: case, count (1), vector, error code, EIP - instruction (0),
;       ESP at the fault - before (0: nothing pushed)
;   5xx page faults (the instruction restarts after the handler maps the page): case, count,
;       vector, error code, CR2 (or 0 when not judged), EIP - expected, ESP at the fault - before;
;       then what the transfer delivered (return address, CS)
;         501 JMP [EBX*4+18000h] at the end of page 17h, its jump table at 18000h, page 18h absent
;         502 CALL [1A000h] at the end of page 19h, the pointer on page 1Ah absent
;         503 CALL FAR [1C000h] at the end of page 1Bh, the pointer on page 1Ch absent
;         504 JMP FAR [1DFFCh]: the offset on page 1Dh, the selector on page 1Eh absent
;         505 JMP [1FFFEh]: a dword pointer across into page 20h absent (CR2 reported only)
;         506 JMP [m], JMP EAX, CALL [m], CALL EAX, JMP FAR [m], CALL FAR [m], each ending a page
;             whose next page is absent: no fault (count 0): their fall-through never executes
;         507 CALL [m] ending page 2Dh, its RET to 2E000h absent: #PF on the fetch, EIP = 1E000h
;   6xx CPL 3, user stack page 3Ch absent below ESP: CALL [m], CALL EAX, CALL FAR [m] (ESP 3D000h),
;       CALL FAR [m] with ESP 3D004h (the second push faults): #PF error 6, CR2 3CFFCh, EIP the
;       CALL, CS 3Bh, the user ESP unchanged; then the CALL completes
;   FFF end: fail count, first failing case
; Status port E0: 01 when the fail count is 0, FFh otherwise.

BITS 32
ORG 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
TIME_PORT   equ 0x80
CYCLE_PORT  equ 0xFC
CODE_BASE   equ 0x00010000
PT_BASE     equ 0x00001000              ; page table of linear 0-3FFFFFh (cr3 = 0)
PERF_N      equ 100
VAR         equ 0x00040000
V_FAILS     equ VAR + 0x00
V_FIRST     equ VAR + 0x04
V_CASE      equ VAR + 0x08
V_NF        equ VAR + 0x0C              ; faults taken
V_VEC       equ VAR + 0x10
V_ERR       equ VAR + 0x14
V_EIP       equ VAR + 0x18
V_CS        equ VAR + 0x1C
V_ESP       equ VAR + 0x20              ; ESP at the fault (the user ESP for CPL 3)
V_CR2       equ VAR + 0x24
V_RESUME    equ VAR + 0x28              ; 0: restart the instruction; else the EIP to resume at
V_MAP       equ VAR + 0x2C              ; page to make present at a #PF (0: none)
V_EXPV      equ VAR + 0x30
V_EXPE      equ VAR + 0x34
V_EXPEIP    equ VAR + 0x38
V_ECR2      equ VAR + 0x3C              ; -1: not judged
V_ESPB      equ VAR + 0x40
V_ESPA      equ VAR + 0x44
V_ESPS      equ VAR + 0x48
V_HIT       equ VAR + 0x4C
V_RET       equ VAR + 0x50
V_RETCS     equ VAR + 0x54
V_CSHI      equ VAR + 0x58
V_CSNOW     equ VAR + 0x5C
V_EXPD      equ VAR + 0x60
V_EXPR      equ VAR + 0x64
V_EXPCS     equ VAR + 0x68
V_BACK      equ VAR + 0x6C
V_FBACK     equ VAR + 0x70              ; m16:32
V_CONT      equ VAR + 0x78
V_CALLEE    equ VAR + 0x7C
V_FPTR      equ VAR + 0x80              ; m16:32
V_FPTR2     equ VAR + 0x88              ; m16:32
V_EXPCNT    equ VAR + 0x90              ; faults expected
V_SAVE      equ VAR + 0x94
V_T0        equ VAR + 0x98
V_P16       equ VAR + 0xA0              ; m16 pointer
V_FP16      equ VAR + 0xA4              ; m16:16

%macro EMIT 1
    push eax
    mov eax, %1
    out DATA_PORT, eax
    pop eax
%endmacro

%macro TSTART 0
    push eax
    in eax, CYCLE_PORT
    mov [V_T0], eax
    pop eax
%endmacro

%macro TSTOP 1
    push eax
    in eax, CYCLE_PORT
    sub eax, [V_T0]
    push eax
    mov eax, 0x8000 + %1
    out TIME_PORT, eax
    pop eax
    out TIME_PORT, eax
    pop eax
%endmacro

%macro ABSENT 1                         ; page %1 not present (CPL 0)
    and dword [PT_BASE + (%1) * 4], 0xFFFFFFFE
    invlpg [(%1) << 12]
%endmacro

; near CALL: case, bytes pushed (4, or 2 with a 16-bit operand), the CALL (to ncallee / ncallee16)
%macro NCALL 3+
    mov dword [V_CASE], %1
    mov dword [V_EXPD], %2
    mov dword [V_EXPR], %%r
    mov dword [V_RET], 0xDEADDEAD
    mov dword [V_ESPS], 0xDEADDEAD
    mov dword [V_HIT], 0
    mov [V_ESPB], esp
    %3
%%r:
    mov [V_ESPA], esp
    call report_ncall
%endmacro

; near JMP: case, the JMP (to njt, which jumps back through V_BACK)
%macro NJMP 2+
    mov dword [V_CASE], %1
    mov dword [V_BACK], %%r
    mov dword [V_ESPS], 0xDEADDEAD
    mov dword [V_HIT], 0
    mov [V_ESPB], esp
    %2
    jmp fell_through
%%r:
    mov [V_ESPA], esp
    call report_njmp
%endmacro

; far CALL: case, bytes pushed (8, or 4 with a 16-bit operand), CS expected in the callee, the CALL
%macro FCALL 4+
    mov dword [V_CASE], %1
    mov dword [V_EXPD], %2
    mov dword [V_EXPR], %%r
    mov dword [V_EXPCS], %3
    mov dword [V_RET], 0xDEADDEAD
    mov dword [V_RETCS], 0xDEADDEAD
    mov dword [V_CSHI], 0xDEADDEAD
    mov dword [V_CSNOW], 0xDEADDEAD
    mov dword [V_ESPS], 0xDEADDEAD
    mov dword [V_HIT], 0
    mov [V_ESPB], esp
    %4
%%r:
    mov [V_ESPA], esp
    call report_fcall
%endmacro

; far JMP: case, CS expected at the target, the JMP (to fjt, which jumps back through V_FBACK)
%macro FJMP 3+
    mov dword [V_CASE], %1
    mov dword [V_FBACK], %%r
    mov word [V_FBACK + 4], 0x08
    mov dword [V_EXPCS], %2
    mov dword [V_CSNOW], 0xDEADDEAD
    mov dword [V_ESPS], 0xDEADDEAD
    mov dword [V_HIT], 0
    mov [V_ESPB], esp
    %3
    jmp fell_through
%%r:
    mov [V_ESPA], esp
    call report_fjmp
%endmacro

; a fault that is skipped: case, vector, error code, the instruction (one statement)
%macro FAULT 4+
    mov dword [V_CASE], %1
    mov dword [V_NF], 0
    mov dword [V_VEC], 0xDEAD
    mov dword [V_ERR], 0xDEAD
    mov dword [V_EIP], 0xDEAD
    mov dword [V_ESP], 0xDEAD
    mov dword [V_RESUME], %%after
    mov dword [V_MAP], 0
    mov dword [V_EXPV], %2
    mov dword [V_EXPE], %3
    mov dword [V_EXPEIP], %%at
    mov [V_ESPB], esp
%%at:
    %4
%%after:
    mov esp, [V_ESPB]
    call report_fault
%endmacro

; a LOCK-prefixed FF form (#UD): case, vector, error code, ModR/M, its disp32
%macro FAULTL 5
    mov dword [V_CASE], %1
    mov dword [V_NF], 0
    mov dword [V_VEC], 0xDEAD
    mov dword [V_ERR], 0xDEAD
    mov dword [V_EIP], 0xDEAD
    mov dword [V_ESP], 0xDEAD
    mov dword [V_RESUME], %%after
    mov dword [V_MAP], 0
    mov dword [V_EXPV], %2
    mov dword [V_EXPE], %3
    mov dword [V_EXPEIP], %%at
    mov [V_ESPB], esp
%%at:
    db 0xF0, 0xFF, %4
    dd %5
%%after:
    mov esp, [V_ESPB]
    call report_fault
%endmacro

; CPL 3 push fault: case, ESP for the CALL, its label, the CALL, bytes it pushes
%macro UPUSH 5+
    mov dword [V_CASE], %1
    mov eax, 0x3C
    int 0x30                            ; page 3Ch absent
    mov dword [V_NF], 0
    mov dword [V_VEC], 0xDEAD
    mov dword [V_ERR], 0xDEAD
    mov dword [V_EIP], 0xDEAD
    mov dword [V_CS], 0xDEAD
    mov dword [V_ESP], 0xDEAD
    mov dword [V_CR2], 0xDEAD
    mov dword [V_RESUME], 0
    mov dword [V_MAP], 0x3C
    mov dword [V_HIT], 0
    mov dword [V_RET], 0xDEADDEAD
    mov [V_SAVE], esp
    mov esp, %2
%3:
    %4
    mov [V_ESPA], esp
    mov esp, [V_SAVE]
    EMIT [V_CASE]
    EMIT [V_NF]
    EMIT [V_VEC]
    EMIT [V_ERR]
    EMIT [V_CR2]
    mov eax, [V_EIP]
    sub eax, %3
    EMIT eax
    EMIT [V_CS]
    mov eax, [V_ESP]
    sub eax, %2
    EMIT eax
    EMIT [V_HIT]
    mov eax, [V_ESPS]
    sub eax, %2 - %5
    EMIT eax
    mov eax, [V_ESPA]
    sub eax, %2
    EMIT eax
    cmp dword [V_NF], 1
    jne %%bad
    cmp dword [V_VEC], 14
    jne %%bad
    cmp dword [V_ERR], 6
    jne %%bad
    cmp dword [V_CR2], 0x0003CFFC
    jne %%bad
    cmp dword [V_EIP], %3
    jne %%bad
    cmp dword [V_CS], 0x3B
    jne %%bad
    cmp dword [V_ESP], %2
    jne %%bad
    cmp dword [V_HIT], 1
    jne %%bad
    cmp dword [V_ESPS], %2 - %5
    jne %%bad
    cmp dword [V_ESPA], %2
    je %%ok
%%bad:
    call note_bad
%%ok:
%endmacro

; a page-fault case: case, page the handler maps, CR2 (-1: not judged), error code, EIP expected,
; faults expected (0 or 1)
%macro PFSET 6
    mov dword [V_CASE], %1
    mov dword [V_NF], 0
    mov dword [V_VEC], 0xDEAD
    mov dword [V_ERR], 0xDEAD
    mov dword [V_EIP], 0xDEAD
    mov dword [V_ESP], 0xDEAD
    mov dword [V_CR2], 0xDEAD
    mov dword [V_RESUME], 0
    mov dword [V_MAP], %2
    mov dword [V_EXPV], 14
    mov dword [V_ECR2], %3
    mov dword [V_EXPE], %4
    mov dword [V_EXPEIP], %5
    mov dword [V_EXPCNT], %6
    mov dword [V_RET], 0xDEADDEAD
    mov dword [V_RETCS], 0xDEADDEAD
    mov [V_ESPB], esp
%endmacro

    jmp near start
align 8
gdt:
    dq 0
    dq 0x00cf9b010000ffff               ; 08: code, base 10000h, 4 GB, 32-bit, DPL 0
    dq 0x00cf93000000ffff               ; 10: data, base 0, 4 GB, DPL 0
    dw 0x0067, tss                      ; 18: 32-bit TSS at CODE_BASE + tss
    db 0x01, 0x89, 0x00, 0x00
    dq 0x00cf1b010000ffff               ; 20: code, NOT present
    dq 0x00cf9b010010ffff               ; 28: code, base 10010h (offsets 16 lower), DPL 0
    dw fcallee, 0x0008, 0x8C00, 0       ; 30: 32-bit call gate -> 08:fcallee, DPL 0
    dq 0x00cffb010000ffff               ; 38: code, base 10000h, DPL 3
    dq 0x00cff3000000ffff               ; 40: data, base 0, 4 GB, DPL 3
    dw fjt, 0x0008, 0x8C00, 0           ; 48: 32-bit call gate -> 08:fjt, DPL 0
gdt_end:
gdt_desc:
    dw gdt_end - gdt - 1
    dd CODE_BASE + gdt

align 8
idt:
    times 6 dq 0
    dw ud_h, 0x0008, 0x8E00, 0          ; 06: #UD
    times 4 dq 0
    dw np_h, 0x0008, 0x8E00, 0          ; 0B: #NP
    dq 0
    dw gp_h, 0x0008, 0x8E00, 0          ; 0D: #GP
    dw pf_h, 0x0008, 0x8E00, 0          ; 0E: #PF
    times 0x30 - 15 dq 0
    dw svc_h, 0x0008, 0xEE00, 0         ; 30: service from CPL 3: EAX = page to make absent
idt_end:
idt_desc:
    dw idt_end - idt - 1
    dd CODE_BASE + idt

align 16
tss:
    dd 0
    dd 0x0003F000                       ; ESP0
    dd 0x10                             ; SS0
    times 0x66 - ($ - tss) db 0
    dw 0x68                             ; no I/O bitmap (IOPL 3 at CPL 3)

times 0x400 - ($ - $$) db 0xCC
start:
    cli
    cld
    lgdt [cs:gdt_desc]
    lidt [cs:idt_desc]
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x0003F000
    mov dword [V_FAILS], 0
    mov dword [V_FIRST], 0
    mov dword [V_RESUME], 0
    mov dword [V_MAP], 0

    ; ---------------------------------------------------------------- 1xx near forms
    mov eax, ncallee
    NCALL 0x101, 4, call eax
    NCALL 0x102, 4, call [CODE_BASE + p_nc]
    mov ebx, CODE_BASE + p_nc - 8 - 12
    mov esi, 3
    NCALL 0x103, 4, call [ebx + esi*4 + 8]
    NCALL 0x104, 4, call [cs:p_ncx]                 ; CS-relative, across a dword
    NCALL 0x105, 2, call word [CODE_BASE + p_nc16]  ; 16-bit operand: pushes IP
    mov eax, ncallee16
    NCALL 0x106, 2, call ax
    mov eax, njt
    NJMP 0x111, jmp eax
    NJMP 0x112, jmp [CODE_BASE + p_nj]
    mov ebx, CODE_BASE + p_nj - 12
    mov esi, 3
    NJMP 0x113, jmp [ebx + esi*4]
    NJMP 0x114, jmp [cs:p_njx]
    NJMP 0x115, jmp word [CODE_BASE + p_nj16]
    mov eax, njt
    NJMP 0x116, jmp ax
    ; targets equal to the next instruction
    mov dword [V_CASE], 0x121
    mov [V_ESPB], esp
    mov eax, c121_n
    call eax
c121_n:
    pop edx
    EMIT [V_CASE]
    mov eax, edx
    sub eax, c121_n
    EMIT eax
    mov eax, esp
    sub eax, [V_ESPB]
    EMIT eax
    cmp edx, c121_n
    jne c121_bad
    cmp esp, [V_ESPB]
    je c121_ok
c121_bad:
    call note_bad
c121_ok:
    mov dword [V_CASE], 0x122
    mov dword [V_FPTR], c122_n
    mov word [V_FPTR + 4], 0x08
    mov [V_ESPB], esp
    call far [V_FPTR]
c122_n:
    pop edx
    pop ecx
    EMIT [V_CASE]
    mov eax, edx
    sub eax, c122_n
    EMIT eax
    movzx eax, cx
    EMIT eax
    cmp edx, c122_n
    jne c122_bad
    cmp cx, 0x08
    jne c122_bad
    cmp esp, [V_ESPB]
    je c122_ok
c122_bad:
    call note_bad
c122_ok:

    ; ---------------------------------------------------------------- 2xx far forms
    FCALL 0x201, 8, 0x08, call far [CODE_BASE + fp_c]
    FCALL 0x202, 8, 0x28, call far [CODE_BASE + fp_c28]
    FCALL 0x203, 8, 0x08, call far [CODE_BASE + fp_gate]        ; call gate 30h
    FCALL 0x204, 4, 0x08, call far word [CODE_BASE + fp16_c]     ; m16:16
    mov ebx, CODE_BASE + fp_cx
    FCALL 0x205, 8, 0x08, call far [ebx]                        ; the pointer across a dword
    FJMP 0x211, 0x08, jmp far [CODE_BASE + fp_j]
    FJMP 0x212, 0x28, jmp far [CODE_BASE + fp_j28]
    FJMP 0x213, 0x08, jmp far [CODE_BASE + fp_jgate]            ; call gate 48h
    FJMP 0x214, 0x08, jmp far word [CODE_BASE + fp16_j]          ; m16:16

    ; ---------------------------------------------------------------- 3xx faults, #UD
    FAULT 0x301, 13, 0x0000, call far [CODE_BASE + fp_null]     ; null selector: #GP(0)
    FAULT 0x302, 13, 0x0010, jmp far [CODE_BASE + fp_data]      ; data segment: #GP(10h)
    FAULT 0x303, 11, 0x0020, call far [CODE_BASE + fp_np]       ; not present: #NP(20h)
    FAULT 0x304, 11, 0x0020, jmp far [CODE_BASE + fp_np]
    FAULT 0x305, 6, 0, db 0xFF, 0xD8                            ; FF /3, mod 3
    FAULT 0x306, 6, 0, db 0xFF, 0xEA                            ; FF /5, mod 3
    FAULTL 0x307, 6, 0, 0x15, CODE_BASE + p_nc                  ; LOCK CALL [m]
    FAULTL 0x308, 6, 0, 0x2D, CODE_BASE + fp_j                  ; LOCK JMP FAR [m]

    ; ---------------------------------------------------------------- 5xx page faults
    ; 501: the jump table right after JMP [m], on an absent page
    ABSENT 0x18
    PFSET 0x501, 0x18, 0x18000, 0, p501_stub, 1
    xor ebx, ebx
    jmp p501_stub
p501_done:
    mov dword [V_RET], 0
    mov dword [V_RETCS], 0
    call report_pf
    ; 502: CALL [m] whose pointer is the next page, absent
    ABSENT 0x1A
    PFSET 0x502, 0x1A, 0x1A000, 0, p502_stub, 1
    mov dword [V_CONT], p502_done
    jmp p502_stub
p502_done:
    mov eax, [V_RET]
    sub eax, 0xA000                     ; the return address: the first byte of page 1Ah
    mov [V_RET], eax
    mov dword [V_RETCS], 0
    call report_pf
    ; 503: CALL FAR [m] whose pointer is the next page, absent
    ABSENT 0x1C
    PFSET 0x503, 0x1C, 0x1C000, 0, p503_stub, 1
    mov dword [V_CONT], p503_done
    jmp p503_stub
p503_done:
    mov eax, [V_RET]
    sub eax, 0xC000
    mov [V_RET], eax
    sub dword [V_RETCS], 0x08
    call report_pf
    ; 504: JMP FAR [m], the selector on an absent page
    ABSENT 0x1E
    PFSET 0x504, 0x1E, 0x1E000, 0, p504_at, 1
p504_at:
    jmp far [0x1DFFC]
    jmp fell_through
p504_t:
    mov dword [V_RET], 0
    mov ax, cs
    movzx eax, ax
    sub eax, 0x08
    mov [V_RETCS], eax
    call report_pf
    ; 505: JMP [m], a dword pointer across into an absent page (CR2 not judged)
    ABSENT 0x20
    PFSET 0x505, 0x20, -1, 0, p505_at, 1
p505_at:
    jmp [0x1FFFE]
    jmp fell_through
p505_t:
    mov dword [V_RET], 0
    mov dword [V_RETCS], 0
    call report_pf
    ; 506: FF /2-/5 ending a page whose next page is absent: no fault
    ABSENT 0x22
    ABSENT 0x24
    ABSENT 0x26
    ABSENT 0x28
    ABSENT 0x2A
    ABSENT 0x2C
    PFSET 0x561, 0x22, -1, 0, 0, 0
    mov dword [V_CONT], p561_done
    jmp p561_stub
p561_done:
    mov dword [V_RET], 0
    mov dword [V_RETCS], 0
    call report_pf
    PFSET 0x562, 0x24, -1, 0, 0, 0
    mov eax, p562_done
    jmp p562_stub
p562_done:
    mov dword [V_RET], 0
    mov dword [V_RETCS], 0
    call report_pf
    PFSET 0x563, 0x26, -1, 0, 0, 0
    mov dword [V_CALLEE], callee_nr
    mov dword [V_CONT], p563_done
    jmp p563_stub
p563_done:
    sub dword [V_RET], 0x16000          ; the return address: the first byte of the absent page
    mov dword [V_RETCS], 0
    call report_pf
    PFSET 0x564, 0x28, -1, 0, 0, 0
    mov dword [V_CONT], p564_done
    mov eax, callee_nr
    jmp p564_stub
p564_done:
    sub dword [V_RET], 0x18000
    mov dword [V_RETCS], 0
    call report_pf
    PFSET 0x565, 0x2A, -1, 0, 0, 0
    mov dword [V_FPTR], p565_done
    mov word [V_FPTR + 4], 0x08
    jmp p565_stub
p565_done:
    mov dword [V_RET], 0
    mov dword [V_RETCS], 0
    call report_pf
    PFSET 0x566, 0x2C, -1, 0, 0, 0
    mov dword [V_FPTR2], fcallee_nr
    mov word [V_FPTR2 + 4], 0x08
    mov dword [V_CONT], p566_done
    jmp p566_stub
p566_done:
    sub dword [V_RET], 0x1C000
    sub dword [V_RETCS], 0x08
    call report_pf
    ; 507: the RET of a CALL [m] goes to an absent page: #PF on the fetch
    ABSENT 0x2E
    PFSET 0x507, 0x2E, 0x2E000, 0, p507_ret, 1
    mov dword [V_CALLEE], retonly
    mov dword [V_CONT], p507_done
    jmp p507_stub
p507_done:
    mov dword [V_RET], 0
    mov dword [V_RETCS], 0
    call report_pf

    ; ---------------------------------------------------------------- timing (port 80h only)
    TSTART
    mov ecx, PERF_N
perf_l:
    call [CODE_BASE + p_perf_ret]
    mov eax, perf_ret
    call eax
    call far [CODE_BASE + fp_perf_c]
    jmp [CODE_BASE + p_perf_j1]
perf_b1:
    mov eax, perf_b2
    jmp eax
perf_b2:
    jmp far [CODE_BASE + fp_perf_j]
perf_b3:
    dec ecx
    jnz perf_l
    TSTOP 1

    ; ---------------------------------------------------------------- 6xx CPL 3: pushes that fault
    mov ax, 0x18
    ltr ax
    push dword 0x43                     ; SS: user data
    push dword 0x0003D800               ; ESP
    push dword 0x00003002               ; EFLAGS: IOPL 3, IF 0
    push dword 0x3B                     ; CS: user code
    push dword ring3
    iretd
ring3:
    mov ax, 0x43
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov dword [V_CALLEE], ucallee
    mov dword [V_FPTR], ufcallee
    mov word [V_FPTR + 4], 0x3B
    UPUSH 0x601, 0x0003D000, u601_at, call [V_CALLEE], 4
    mov ebx, ucallee
    UPUSH 0x602, 0x0003D000, u602_at, call ebx, 4
    UPUSH 0x603, 0x0003D000, u603_at, call far [V_FPTR], 8
    UPUSH 0x604, 0x0003D004, u604_at, call far [V_FPTR], 8

    ; ---------------------------------------------------------------- end (CPL 3, IOPL 3)
    EMIT 0xFFF
    EMIT [V_FAILS]
    EMIT [V_FIRST]
    mov eax, [V_FAILS]
    neg eax                             ; CF = 1 unless EAX was 0
    sbb al, al
    or al, 0x01
    out STATUS_PORT, al
    jmp $

fell_through:
    EMIT 0xEEE
    EMIT [V_CASE]
    mov al, 0xFF
    out STATUS_PORT, al
    jmp $

; ---------------------------------------------------------------- helpers
note_bad:
    inc dword [V_FAILS]
    cmp dword [V_FIRST], 0
    jne nb_r
    push eax
    mov eax, [V_CASE]
    mov [V_FIRST], eax
    pop eax
nb_r:
    ret

report_ncall:
    push eax
    EMIT [V_CASE]
    mov eax, [V_RET]
    sub eax, [V_EXPR]
    EMIT eax
    mov eax, [V_ESPB]
    sub eax, [V_ESPS]
    EMIT eax
    EMIT [V_HIT]
    mov eax, [V_ESPA]
    sub eax, [V_ESPB]
    EMIT eax
    mov eax, [V_RET]
    cmp eax, [V_EXPR]
    jne rn_bad
    mov eax, [V_ESPB]
    sub eax, [V_ESPS]
    cmp eax, [V_EXPD]
    jne rn_bad
    cmp dword [V_HIT], 1
    jne rn_bad
    mov eax, [V_ESPA]
    cmp eax, [V_ESPB]
    je rn_ok
rn_bad:
    call note_bad
rn_ok:
    pop eax
    ret

report_njmp:
    push eax
    EMIT [V_CASE]
    mov eax, [V_ESPB]
    sub eax, [V_ESPS]
    EMIT eax
    EMIT [V_HIT]
    mov eax, [V_ESPA]
    sub eax, [V_ESPB]
    EMIT eax
    cmp dword [V_HIT], 1
    jne rj_bad
    mov eax, [V_ESPS]
    cmp eax, [V_ESPB]
    jne rj_bad
    mov eax, [V_ESPA]
    cmp eax, [V_ESPB]
    je rj_ok
rj_bad:
    call note_bad
rj_ok:
    pop eax
    ret

report_fcall:
    push eax
    EMIT [V_CASE]
    mov eax, [V_RET]
    sub eax, [V_EXPR]
    EMIT eax
    mov eax, [V_ESPB]
    sub eax, [V_ESPS]
    EMIT eax
    EMIT [V_HIT]
    mov eax, [V_ESPA]
    sub eax, [V_ESPB]
    EMIT eax
    mov eax, [V_RETCS]
    sub eax, 0x08
    EMIT eax
    mov eax, [V_CSNOW]
    sub eax, [V_EXPCS]
    EMIT eax
    EMIT [V_CSHI]                       ; reported only
    mov eax, [V_RET]
    cmp eax, [V_EXPR]
    jne rf_bad
    mov eax, [V_ESPB]
    sub eax, [V_ESPS]
    cmp eax, [V_EXPD]
    jne rf_bad
    cmp dword [V_HIT], 1
    jne rf_bad
    mov eax, [V_ESPA]
    cmp eax, [V_ESPB]
    jne rf_bad
    cmp dword [V_RETCS], 0x08
    jne rf_bad
    mov eax, [V_CSNOW]
    cmp eax, [V_EXPCS]
    je rf_ok
rf_bad:
    call note_bad
rf_ok:
    pop eax
    ret

report_fjmp:
    push eax
    EMIT [V_CASE]
    mov eax, [V_ESPB]
    sub eax, [V_ESPS]
    EMIT eax
    EMIT [V_HIT]
    mov eax, [V_CSNOW]
    sub eax, [V_EXPCS]
    EMIT eax
    mov eax, [V_ESPA]
    sub eax, [V_ESPB]
    EMIT eax
    cmp dword [V_HIT], 1
    jne rfj_bad
    mov eax, [V_ESPS]
    cmp eax, [V_ESPB]
    jne rfj_bad
    mov eax, [V_CSNOW]
    cmp eax, [V_EXPCS]
    jne rfj_bad
    mov eax, [V_ESPA]
    cmp eax, [V_ESPB]
    je rfj_ok
rfj_bad:
    call note_bad
rfj_ok:
    pop eax
    ret

report_fault:
    push eax
    EMIT [V_CASE]
    EMIT [V_NF]
    EMIT [V_VEC]
    EMIT [V_ERR]
    mov eax, [V_EIP]
    sub eax, [V_EXPEIP]
    EMIT eax
    mov eax, [V_ESP]
    sub eax, [V_ESPB]
    EMIT eax
    cmp dword [V_NF], 1
    jne rfa_bad
    mov eax, [V_VEC]
    cmp eax, [V_EXPV]
    jne rfa_bad
    mov eax, [V_ERR]
    cmp eax, [V_EXPE]
    jne rfa_bad
    mov eax, [V_EIP]
    cmp eax, [V_EXPEIP]
    jne rfa_bad
    mov eax, [V_ESP]
    cmp eax, [V_ESPB]
    je rfa_ok
rfa_bad:
    call note_bad
rfa_ok:
    pop eax
    ret

report_pf:                              ; after a page-fault case (V_RET / V_RETCS: deltas, 0 = good)
    push eax
    EMIT [V_CASE]
    EMIT [V_NF]
    cmp dword [V_EXPCNT], 0
    je rp_none
    EMIT [V_VEC]
    EMIT [V_ERR]
    mov eax, [V_CR2]
    cmp dword [V_ECR2], -1
    jne rp_cr2
    xor eax, eax                        ; not judged: not sent either
rp_cr2:
    EMIT eax
    mov eax, [V_EIP]
    sub eax, [V_EXPEIP]
    EMIT eax
    mov eax, [V_ESP]
    sub eax, [V_ESPB]
    EMIT eax
rp_none:
    EMIT [V_RET]
    EMIT [V_RETCS]
    mov eax, [V_NF]
    cmp eax, [V_EXPCNT]
    jne rp_bad
    cmp dword [V_RET], 0
    jne rp_bad
    cmp dword [V_RETCS], 0
    jne rp_bad
    cmp dword [V_EXPCNT], 0
    je rp_ok
    cmp dword [V_VEC], 14
    jne rp_bad
    mov eax, [V_ERR]
    cmp eax, [V_EXPE]
    jne rp_bad
    mov eax, [V_EIP]
    cmp eax, [V_EXPEIP]
    jne rp_bad
    mov eax, [V_ESP]
    cmp eax, [V_ESPB]
    jne rp_bad
    cmp dword [V_ECR2], -1
    je rp_ok
    mov eax, [V_CR2]
    cmp eax, [V_ECR2]
    je rp_ok
rp_bad:
    call note_bad
rp_ok:
    pop eax
    ret

; ---------------------------------------------------------------- handlers (CPL 0)
pf_h:                                   ; #PF: record, map V_MAP, restart (or resume at V_RESUME)
    push eax
    mov eax, [esp + 4]
    mov [V_ERR], eax
    mov eax, [esp + 8]
    mov [V_EIP], eax
    mov eax, [esp + 12]
    mov [V_CS], eax
    test al, 3
    jz pf_k
    mov eax, [esp + 20]                 ; the user ESP
    jmp pf_s
pf_k:
    lea eax, [esp + 20]                 ; ESP before the frame (no privilege change)
pf_s:
    mov [V_ESP], eax
    mov eax, cr2
    mov [V_CR2], eax
    mov dword [V_VEC], 14
    inc dword [V_NF]
    mov eax, [V_MAP]
    or eax, eax
    jz pf_nomap
    or dword [PT_BASE + eax*4], 1
    shl eax, 12
    invlpg [eax]
pf_nomap:
    mov eax, [V_RESUME]
    or eax, eax
    jz pf_restart
    mov [esp + 8], eax
pf_restart:
    pop eax
    add esp, 4                          ; the error code
    iretd

gp_h:                                   ; #GP: record, resume at V_RESUME
    push dword 13
    jmp err_common
np_h:                                   ; #NP
    push dword 11
err_common:
    xchg eax, [esp]                     ; EAX = vector, the old EAX on the stack
    mov [V_VEC], eax
    mov eax, [esp + 4]
    mov [V_ERR], eax
    mov eax, [esp + 8]
    mov [V_EIP], eax
    lea eax, [esp + 20]
    mov [V_ESP], eax
    inc dword [V_NF]
    mov eax, [V_RESUME]
    mov [esp + 8], eax
    pop eax
    add esp, 4
    iretd

ud_h:                                   ; #UD: record, resume at V_RESUME
    push eax
    mov eax, [esp + 4]
    mov [V_EIP], eax
    lea eax, [esp + 16]
    mov [V_ESP], eax
    mov dword [V_VEC], 6
    mov dword [V_ERR], 0
    inc dword [V_NF]
    mov eax, [V_RESUME]
    mov [esp + 4], eax
    pop eax
    iretd

svc_h:                                  ; INT 30h from CPL 3: page EAX not present
    and dword [PT_BASE + eax*4], 0xFFFFFFFE
    push eax
    shl eax, 12
    invlpg [eax]
    pop eax
    iretd

; ---------------------------------------------------------------- targets
ncallee:
    mov [V_ESPS], esp
    push eax
    mov eax, [esp + 4]
    mov [V_RET], eax
    pop eax
    inc dword [V_HIT]
    ret

ncallee16:                              ; called with a 16-bit operand: a word was pushed
    mov [V_ESPS], esp
    push eax
    movzx eax, word [esp + 4]
    mov [V_RET], eax
    pop eax
    inc dword [V_HIT]
    o16 ret

njt:
    mov [V_ESPS], esp
    inc dword [V_HIT]
    jmp [V_BACK]

fcallee:                                ; also run as 28h:(fcallee-16) and through gate 30h
    mov [V_ESPS], esp
    push eax
    mov eax, [esp + 4]
    mov [V_RET], eax
    movzx eax, word [esp + 8]
    mov [V_RETCS], eax
    movzx eax, word [esp + 10]
    mov [V_CSHI], eax
    mov ax, cs
    movzx eax, ax
    mov [V_CSNOW], eax
    pop eax
    inc dword [V_HIT]
    retf

fcallee16:                              ; called with a 16-bit operand: IP and CS words
    mov [V_ESPS], esp
    push eax
    movzx eax, word [esp + 4]
    mov [V_RET], eax
    movzx eax, word [esp + 6]
    mov [V_RETCS], eax
    mov dword [V_CSHI], 0
    mov ax, cs
    movzx eax, ax
    mov [V_CSNOW], eax
    pop eax
    inc dword [V_HIT]
    o16 retf

fjt:                                    ; also run as 28h:(fjt-16) and through gate 48h
    mov [V_ESPS], esp
    push eax
    mov ax, cs
    movzx eax, ax
    mov [V_CSNOW], eax
    pop eax
    inc dword [V_HIT]
    jmp far [V_FBACK]

callee_nr:                              ; pops the return address and goes on at V_CONT
    pop dword [V_RET]
    jmp [V_CONT]

fcallee_nr:                             ; pops EIP and CS, goes on at V_CONT
    pop dword [V_RET]
    pop dword [V_RETCS]
    and dword [V_RETCS], 0xFFFF
    jmp [V_CONT]

retonly:
    ret

ucallee:                                ; CPL 3
    mov [V_ESPS], esp
    inc dword [V_HIT]
    ret

ufcallee:                               ; CPL 3, far
    mov [V_ESPS], esp
    inc dword [V_HIT]
    retf

perf_ret: ret
perf_retf: retf
perf_j1: jmp [CODE_BASE + p_perf_b1]
perf_j2: jmp [CODE_BASE + p_perf_b3]

; ---------------------------------------------------------------- pointers
align 16
p_nc:       dd ncallee                  ; 00
            db 0, 0, 0
p_ncx:      dd ncallee                  ; 07: across a dword
            times 0x10 - ($ - p_nc) db 0
p_nc16:     dw ncallee16                ; 10
            times 0x14 - ($ - p_nc) db 0
p_nj:       dd njt                      ; 14
            db 0
p_njx:      dd njt                      ; 19: across a dword
            times 0x20 - ($ - p_nc) db 0
p_nj16:     dw njt                      ; 20
            times 0x28 - ($ - p_nc) db 0
fp_c:       dd fcallee
            dw 0x08
fp_c28:     dd fcallee - 16
            dw 0x28
fp_gate:    dd 0x12345678               ; the offset of a gate pointer is ignored
            dw 0x30
fp16_c:     dw fcallee16, 0x08          ; m16:16
            db 0
fp_cx:      dd fcallee                  ; across a dword
            dw 0x08
fp_j:       dd fjt
            dw 0x08
fp_j28:     dd fjt - 16
            dw 0x28
fp_jgate:   dd 0
            dw 0x48
fp16_j:     dw fjt, 0x08
fp_null:    dd fcallee
            dw 0x00
fp_data:    dd fcallee
            dw 0x10
fp_np:      dd fcallee
            dw 0x20
p_perf_ret: dd perf_ret
fp_perf_c:  dd perf_retf
            dw 0x08
p_perf_j1:  dd perf_j1
p_perf_b1:  dd perf_b1
p_perf_b3:  dd perf_b3
fp_perf_j:  dd perf_j2
            dw 0x08

; ---------------------------------------------------------------- code and data at page ends
; offset X is linear 10000h + X: page p starts at offset (p - 10h) * 1000h
times 0x8000 - 7 - ($ - $$) db 0xCC
p501_stub:                              ; ends at the end of page 17h
    jmp [ebx*4 + 0x18000]
times 0x8000 - ($ - $$) db 0xCC
    dd p501_done                        ; the jump table, page 18h
times 0xA000 - 6 - ($ - $$) db 0xCC
p502_stub:
    call [0x1A000]
times 0xA000 - ($ - $$) db 0xCC
    dd callee_nr                        ; page 1Ah
times 0xC000 - 6 - ($ - $$) db 0xCC
p503_stub:
    call far [0x1C000]
times 0xC000 - ($ - $$) db 0xCC
    dd fcallee_nr                       ; page 1Ch
    dw 0x08
times 0xDFFC - ($ - $$) db 0xCC
    dd p504_t                           ; the offset on page 1Dh
    dw 0x08                             ; the selector on page 1Eh
times 0xFFFE - ($ - $$) db 0xCC
    dd p505_t                           ; across into page 20h
times 0x12000 - 6 - ($ - $$) db 0xCC
p561_stub:
    jmp [V_CONT]
times 0x14000 - 2 - ($ - $$) db 0xCC
p562_stub:
    jmp eax
times 0x16000 - 6 - ($ - $$) db 0xCC
p563_stub:
    call [V_CALLEE]
times 0x18000 - 2 - ($ - $$) db 0xCC
p564_stub:
    call eax
times 0x1A000 - 6 - ($ - $$) db 0xCC
p565_stub:
    jmp far [V_FPTR]
times 0x1C000 - 6 - ($ - $$) db 0xCC
p566_stub:
    call far [V_FPTR2]
times 0x1E000 - 6 - ($ - $$) db 0xCC
p507_stub:
    call [V_CALLEE]
times 0x1E000 - ($ - $$) db 0xCC
p507_ret:                               ; page 2Eh, absent until the #PF handler maps it
    jmp [V_CONT]
