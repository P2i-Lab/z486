; p2i_pushf_pm.asm - P2i Lab: PUSHF / PUSHFD in V86 mode and the #GP(0) paths that share
; their first microcode words (lot r1, change "pushf")
;
; The real-mode / V86 routine of PUSHF / PUSHFD is now 7F9 (eSP <- SIGMA, the IOPL test, jump to
; the store 7F4) and 7FA (SIGMA = EFLAGS AND 00047FD7h in the delay slot). CLI and STI whose IOPL
; test fails fall through 7F9 and 7FA too, as PUSHF / PUSHFD in V86 mode at IOPL < 3 do: that
; path now writes eSP and SIGMA before 85D / 89A rewrite them, and the #GP(0) frames must not
; change. Everything is recorded in a buffer (linear 30100h) and sent to port E4 by ring 0 at
; the end of each phase, so that the base core and the changed core can be compared word for
; word; the architecturally fixed results are judged too (a mismatch records EEEEh and the
; address after the failing check; the status is FFh at the end).
;   Phase P1 (ring 3, IOPL 0, 16-bit SS, ESP = A5A57F00h) and P2 (ring 3, IOPL 0, 32-bit flat
;     SS, ESP = 00046F00h): PUSHF / PUSHFD (protected-mode routine, for reference), then CLI,
;     STI, 66 CLI, 26 STI, F3 CLI and PUSHF + CLI, each with SIGMA = 0BADF00Dh left by an ADD
;     just before: #GP(0) at the instruction, the ring-0 frame (error code, EIP, CS, EFLAGS,
;     ESP, SS) recorded and judged (ESP and the error code as at the instruction start).
;   Phase V1 (V86, IOPL 3, ESP = 5A5A8000h): the forms of the real-mode program (06xx), the
;     sequences (07xx), the flag writers back to back (08xx), POPF / IRET before the push
;     (09xx), #SS on the store (SP = 1, 2, 3: reported, restart at SP = 8000h), #PF on the
;     store (page not present, with a successor PUSHF, across two pages: frame, error code 6,
;     CR2, restart), INTR during chains of 300 pushes (0Cxx), and the timing chains (cycle
;     counts to port 80h only).
;   Phase V2 (V86, IOPL 0, ESP = 5A5A8000h): PUSHF, PUSHFD and prefixed forms, CLI, STI,
;     prefixed forms: #GP(0) with the V86 frame (EIP, CS, EFLAGS, ESP, SS, ES, DS, FS, GS),
;     nothing stored, SP unchanged.
; Status port E0: 01 when every judged check passed, FFh otherwise.

BITS 16
org 0

STATUS_PORT    equ 0xE0
DATA_PORT      equ 0xE4
SIGNAL_PORT    equ 0xE8
SIG_CYC_PORT   equ 0xEC
SIG_INSTR_PORT equ 0xF0
SIG_VEC_PORT   equ 0xF4
CYCLE_PORT     equ 0xFC
TIME_PORT      equ 0x80
INTR_VEC       equ 0x20

CODE_BASE  equ 0x00010000
RING0_TOP  equ 0x0007E000
PD_BASE    equ 0x00060000
PT_BASE    equ 0x00061000
NPAGES     equ 128                  ; identity map of the first 512 KB, user / write

SEL_CODE0  equ 0x08                 ; 32-bit code, base 10000h
SEL_DATA0  equ 0x10                 ; flat data
SEL_CODE3  equ 0x18                 ; 16-bit code, base 10000h, DPL 3
SEL_D3_16  equ 0x20                 ; 16-bit data (B = 0), base 40000h, 64 KB, DPL 3
SEL_D3_32  equ 0x28                 ; flat data, B = 1, DPL 3
SEL_TSS    equ 0x30

GSEG       equ 0x3000               ; V86 data and stack segment (linear 30000h)
GLIN       equ 0x00030000
; guest variables and the mailbox shared with ring 0 (offsets in GSEG; linear GLIN + offset)
G_RESESP   equ 0x0080
G_RESEAX   equ 0x0084
G_RESECX   equ 0x0088
G_RESLO    equ 0x008C
G_RESHI    equ 0x008E
G_RESBELOW equ 0x0090
G_W        equ 0x0092               ; four words
M_TAG      equ 0x00A0               ; ring 3: the address after a failing check
M_INTCNT   equ 0x00C0
M_INTEIP   equ 0x00C4
M_INTESP   equ 0x00C8
M_INTEFL   equ 0x00CC
M_CR2      equ 0x00D0               ; expected CR2 (FFFFFFFFh: not judged)
M_T        equ 0x00D4               ; three cycle stamps
M_EXPSS    equ 0x00E0
M_EXPCS    equ 0x00E2
M_LEN      equ 0x00E4               ; length of the instruction a #GP skips
M_FIXSP    equ 0x00E6               ; SP of the restart after a #SS
M_SEEN     equ 0x00E8               ; vector of the last fault
M_ERR      equ 0x00EA               ; expected error code
M_GPCNT    equ 0x00EC
M_PAGE     equ 0x00EE               ; the page the last INT 30h function 2 made not present
M_PTR      equ 0x00F0               ; linear address of the next record word
M_MIS      equ 0x00F4               ; judged mismatches
M_SITE     equ 0x00F8               ; EIP expected in the fault frame
M_ESP      equ 0x00FC               ; ESP expected in the fault frame
BUF        equ 0x0100               ; records, up to 0FFFh
G_CASE     equ 0x8000
G_SCR      equ 0x9000
G_SAFE     equ 0xA000
G_MEMOP    equ 0xB000
CHAIN_N    equ 300

;------------------------------------------------------------------------------------------
; real mode: into protected mode
;------------------------------------------------------------------------------------------
start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    lgdt [gdt_desc]
    lidt [idt_desc]
    mov eax, cr0
    or eax, 1
    mov cr0, eax
    jmp dword SEL_CODE0:pm32

;------------------------------------------------------------------------------------------
; ring 0
;------------------------------------------------------------------------------------------
BITS 32

%macro JUDGE 2                      ; ring 0: %1 must equal %2
    cmp %1, %2
    je %%ok
    call r0_bad
%%ok:
%endmacro

pm32:
    mov ax, SEL_DATA0
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov esp, RING0_TOP
    mov ax, SEL_TSS
    ltr ax
    mov edi, PD_BASE                ; page directory and one page table
    xor eax, eax
    mov ecx, 2048
    rep stosd
    mov dword [PD_BASE], PT_BASE | 7
    mov edi, PT_BASE
    mov eax, 7
    mov ecx, NPAGES
.pt:
    stosd
    add eax, 0x1000
    loop .pt
    mov eax, PD_BASE
    mov cr3, eax
    mov eax, cr0
    or eax, 0x80000000
    mov cr0, eax
    jmp .pg
.pg:
    mov dword [GLIN + M_PTR], GLIN + BUF
    mov word [GLIN + M_MIS], 0
    mov ax, 0x5250
    out DATA_PORT, ax

    ; P1: ring 3, IOPL 0, 16-bit stack with a non-zero upper half of ESP
    mov dword [CODE_BASE + r0_next], after_p1
    push dword SEL_D3_16 | 3
    push dword 0xA5A57F00
    push dword 0x00000002
    push dword SEL_CODE3 | 3
    push dword r3_main
    iretd
after_p1:
    mov ax, 0x5031
    out DATA_PORT, ax
    call dump

    ; P2: ring 3, IOPL 0, 32-bit flat stack
    mov dword [CODE_BASE + r0_next], after_p2
    push dword SEL_D3_32 | 3
    push dword 0x00046F00
    push dword 0x00000002
    push dword SEL_CODE3 | 3
    push dword r3_main
    iretd
after_p2:
    mov ax, 0x5032
    out DATA_PORT, ax
    call dump

    ; V1: V86 mode, IOPL 3
    mov dword [CODE_BASE + r0_next], after_v1
    push dword GSEG                 ; GS
    push dword GSEG                 ; FS
    push dword GSEG                 ; DS
    push dword GSEG                 ; ES
    push dword GSEG                 ; SS
    push dword 0x5A5A8000           ; ESP
    push dword 0x00023002           ; EFLAGS: VM, IOPL 3, IF 0
    push dword 0x1000               ; CS
    push dword v86_main
    iretd
after_v1:
    mov ax, 0x5033
    out DATA_PORT, ax
    call dump
    mov eax, [GLIN + M_T + 4]
    sub eax, [GLIN + M_T]
    out TIME_PORT, eax              ; 512 PUSHF in V86 mode (+ one service call)
    mov eax, [GLIN + M_T + 8]
    sub eax, [GLIN + M_T + 4]
    out TIME_PORT, eax              ; 512 PUSHFD

    ; V2: V86 mode, IOPL 0
    mov dword [CODE_BASE + r0_next], after_v2
    push dword GSEG
    push dword GSEG
    push dword GSEG
    push dword GSEG
    push dword GSEG
    push dword 0x5A5A8000
    push dword 0x00020002           ; EFLAGS: VM, IOPL 0, IF 0
    push dword 0x1000
    push dword v86_iopl0
    iretd
after_v2:
    mov ax, 0x5034
    out DATA_PORT, ax
    call dump

    mov ax, 0x0FFF
    out DATA_PORT, ax
    mov ax, [GLIN + M_MIS]
    out DATA_PORT, ax
    cmp word [GLIN + M_MIS], 0
    jne .fail
    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $
.fail:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

dump:                               ; the records to port E4, then an empty buffer
    push esi
    mov esi, GLIN + BUF
.l:
    cmp esi, [GLIN + M_PTR]
    jae .d
    mov ax, [esi]
    out DATA_PORT, ax
    add esi, 2
    jmp .l
.d:
    mov dword [GLIN + M_PTR], GLIN + BUF
    pop esi
    ret

r0_put:                             ; AX -> the records (DS flat)
    push edi
    mov edi, [GLIN + M_PTR]
    mov [edi], ax
    add dword [GLIN + M_PTR], 2
    pop edi
    ret
r0_put32:
    call r0_put
    ror eax, 16
    call r0_put
    ror eax, 16
    ret
r0_bad:                             ; a judged check failed
    inc word [GLIN + M_MIS]
    push eax
    mov ax, 0xEEEE
    call r0_put
    mov eax, [esp+4]                ; the address after the failing check's call
    call r0_put
    pop eax
    ret

r0_frame:                           ; EBP: [ebp+4] error code, +8 EIP, +12 CS, +16 EFLAGS, +20 ESP,
    mov eax, [ebp+4]                ; +24 SS, from V86 mode +28 ES, +32 DS, +36 FS, +40 GS
    call r0_put
    JUDGE ax, [GLIN + M_ERR]
    mov eax, [ebp+8]
    call r0_put32
    JUDGE eax, [GLIN + M_SITE]
    mov eax, [ebp+12]
    call r0_put
    JUDGE ax, [GLIN + M_EXPCS]
    mov eax, [ebp+16]
    call r0_put32
    mov eax, [ebp+20]
    call r0_put32
    JUDGE eax, [GLIN + M_ESP]
    mov eax, [ebp+24]
    call r0_put
    JUDGE ax, [GLIN + M_EXPSS]
    test dword [ebp+16], 0x00020000
    jz .pm
    mov eax, [ebp+28]
    call r0_put
    JUDGE ax, GSEG
    mov eax, [ebp+32]
    call r0_put
    JUDGE ax, GSEG
    mov eax, [ebp+36]
    call r0_put
    JUDGE ax, GSEG
    mov eax, [ebp+40]
    call r0_put
    JUDGE ax, GSEG
.pm:
    ret

r0_stop:                            ; an unexpected fault (EBP: its frame, AX: the vector): the
    push eax                        ; records so far, DEADh, vector, error code, EIP, ESP; FFh
    call dump
    mov ax, 0xDEAD
    out DATA_PORT, ax
    pop eax
    out DATA_PORT, ax
    mov eax, [ebp+4]
    out DATA_PORT, ax
    mov eax, [ebp+8]
    out DATA_PORT, ax
    shr eax, 16
    out DATA_PORT, ax
    mov eax, [ebp+20]
    out DATA_PORT, ax
    shr eax, 16
    out DATA_PORT, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

isr_gp:
    push ebp
    mov ebp, esp
    push ds
    push eax
    push ebx
    mov ax, SEL_DATA0
    mov ds, ax
    mov ebx, [ebp+8]
    cmp byte [CODE_BASE + ebx], 0xCD    ; INT n in V86 mode at IOPL < 3: the end of the phase
    je svc_exit
    cmp ebx, [GLIN + M_SITE]
    je .expected
    mov ax, 13
    jmp r0_stop
.expected:
    inc word [GLIN + M_GPCNT]
    mov word [GLIN + M_SEEN], 13
    mov ax, 0x0D0D
    call r0_put
    call r0_frame
    movzx eax, word [GLIN + M_LEN]
    add [ebp+8], eax                ; resume after the instruction
    pop ebx
    pop eax
    pop ds
    pop ebp
    add esp, 4
    iretd

isr_ss:
    push ebp
    mov ebp, esp
    push ds
    push eax
    push ebx
    mov ax, SEL_DATA0
    mov ds, ax
    mov ebx, [ebp+8]
    cmp ebx, [GLIN + M_SITE]
    je .expected
    mov ax, 12
    jmp r0_stop
.expected:
    mov word [GLIN + M_SEEN], 12
    mov ax, 0x0C0C
    call r0_put
    call r0_frame
    mov ax, [GLIN + M_FIXSP]
    mov [ebp+20], ax                ; restart with SP = M_FIXSP (the upper half of ESP kept)
    pop ebx
    pop eax
    pop ds
    pop ebp
    add esp, 4
    iretd

isr_pf:
    push ebp
    mov ebp, esp
    push ds
    push eax
    push ebx
    mov ax, SEL_DATA0
    mov ds, ax
    mov ebx, [ebp+8]
    cmp ebx, [GLIN + M_SITE]
    jne .unexpected
    cmp word [GLIN + M_ERR], 6      ; a #PF is expected only in the 0Bxx cases
    je .expected
.unexpected:
    mov ax, 14
    jmp r0_stop
.expected:
    mov word [GLIN + M_SEEN], 14
    mov ax, 0x0E0E
    call r0_put
    call r0_frame
    mov eax, cr2
    call r0_put32
    cmp dword [GLIN + M_CR2], 0xFFFFFFFF
    je .nocr2
    JUDGE eax, [GLIN + M_CR2]
.nocr2:
    movzx ebx, word [GLIN + M_PAGE]
    or dword [PT_BASE + ebx*4], 1   ; present again: the instruction restarts
    shl ebx, 12
    invlpg [ebx]
    pop ebx
    pop eax
    pop ds
    pop ebp
    add esp, 4
    iretd

isr_intr:                           ; INTR from V86 mode: count, EIP, EFLAGS, ESP
    push ds
    push eax
    mov ax, SEL_DATA0
    mov ds, ax
    inc word [GLIN + M_INTCNT]
    mov eax, [esp+8]
    mov [GLIN + M_INTEIP], eax
    mov eax, [esp+16]
    mov [GLIN + M_INTEFL], eax
    mov eax, [esp+20]
    mov [GLIN + M_INTESP], eax
    pop eax
    pop ds
    iretd

isr_svc:                            ; INT 30h: AX = 1 end of the phase, 2 unmap page BX,
    push ds                         ; 3 INTR after BX cycles, 4 cycle stamp BX
    push ebx
    push ecx
    mov cx, SEL_DATA0
    mov ds, cx
    cmp ax, 1
    je svc_exit
    cmp ax, 2
    je .unmap
    cmp ax, 3
    je .arm
    cmp ax, 4
    je .stamp
    mov ax, 0xDEAF
    out DATA_PORT, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
.unmap:
    movzx ebx, bx
    mov [GLIN + M_PAGE], bx
    and dword [PT_BASE + ebx*4], 0xFFFFFFFE
    shl ebx, 12
    invlpg [ebx]
    jmp .ret
.arm:
    push eax
    mov ax, bx
    out SIG_CYC_PORT, ax
    xor ax, ax
    out SIG_INSTR_PORT, ax
    mov ax, INTR_VEC
    out SIG_VEC_PORT, ax
    mov al, 1
    out SIGNAL_PORT, al
    pop eax
    jmp .ret
.stamp:
    push eax
    movzx ebx, bx
    in eax, CYCLE_PORT
    mov [GLIN + M_T + ebx*4], eax
    pop eax
.ret:
    pop ecx
    pop ebx
    pop ds
    iretd

svc_exit:                           ; drop the ring-3 / V86 context, go on with the next phase
    mov ax, SEL_DATA0
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov esp, RING0_TOP
    jmp [CODE_BASE + r0_next]

isr_other:                          ; any other vector: the test stops
    mov ax, SEL_DATA0
    mov ds, ax
    mov ax, 0xDEAD
    out DATA_PORT, ax
    mov eax, [esp]
    out DATA_PORT, ax
    mov eax, [esp+4]
    out DATA_PORT, ax
    mov eax, [esp+8]
    out DATA_PORT, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

;------------------------------------------------------------------------------------------
; ring 3, 16-bit code (P1 and P2): FS = flat data (records and mailbox)
;------------------------------------------------------------------------------------------
BITS 16

%macro R3CHK 2                      ; (no stack addressing: SP and ESP differ on the 16-bit stack)
    cmp %1, %2
    je %%ok
    mov word [fs:dword GLIN + M_TAG], %%ok
    call r3_bad
%%ok:
%endmacro

; R3GP {instruction}: #GP(0) expected at it, with ESP as now; SIGMA = 0BADF00Dh before it
%macro R3GP 1+
    mov dword [fs:dword GLIN + M_SITE], %%site
    mov [fs:dword GLIN + M_ESP], esp
    mov word [fs:dword GLIN + M_LEN], %%end - %%site
    mov word [fs:dword GLIN + M_GPCNT], 0
    mov eax, 0x0BADF00D
    add eax, 0
%%site:
    %1
%%end:
    mov ax, [fs:dword GLIN + M_GPCNT]
    call r3_put
    R3CHK ax, 1
    mov eax, esp
    R3CHK eax, [fs:dword GLIN + M_ESP]
%endmacro

r3_main:
    mov ax, SEL_D3_32 | 3
    mov fs, ax
    mov edx, esp                    ; ESP at entry
    mov word [fs:dword GLIN + M_EXPCS], SEL_CODE3 | 3
    mov [fs:dword GLIN + M_EXPSS], ss
    mov word [fs:dword GLIN + M_ERR], 0
    mov ax, 0x3100
    call r3_put
    mov eax, edx
    call r3_put32

    ; protected-mode PUSHF / PUSHFD (routine 7F2), for reference
    push word 0x08D7
    popf
    pushf
    mov ecx, esp
    pop ax
    call r3_put
    R3CHK ax, 0x08D7
    mov eax, ecx
    call r3_put32
    lea eax, [edx-2]
    R3CHK ecx, eax
    push dword 0x00040CD7
    popfd
    pushfd
    mov ecx, esp
    pop eax
    call r3_put32
    R3CHK eax, 0x00040CD7
    mov eax, ecx
    call r3_put32
    lea eax, [edx-4]
    R3CHK ecx, eax
    push dword 0x00000002
    popfd

    ; CLI and STI at CPL 3 > IOPL: #GP(0) through 7F7, 7F8, 7F9, 7FA, 7FB-801
    R3GP cli
    R3GP sti
    R3GP db 0x66, 0xFA
    R3GP db 0x26, 0xFB
    R3GP db 0xF3, 0xFA
    lea eax, [esp-2]                ; PUSHF right before CLI: SIGMA = its image
    mov [fs:dword GLIN + M_ESP], eax
    mov dword [fs:dword GLIN + M_SITE], r3_pc_site
    mov word [fs:dword GLIN + M_LEN], 1
    mov word [fs:dword GLIN + M_GPCNT], 0
    pushf
r3_pc_site:
    cli
    mov ecx, esp
    pop ax
    mov ax, [fs:dword GLIN + M_GPCNT]
    call r3_put
    R3CHK ax, 1
    R3CHK ecx, [fs:dword GLIN + M_ESP]
    mov ax, 1                       ; end of the phase
    int 0x30
    jmp $

r3_put:                             ; AX -> the records
    push edi
    mov edi, [fs:dword GLIN + M_PTR]
    mov [fs:edi], ax
    add dword [fs:dword GLIN + M_PTR], 2
    pop edi
    ret
r3_put32:
    call r3_put
    ror eax, 16
    call r3_put
    ror eax, 16
    ret
r3_bad:
    inc word [fs:dword GLIN + M_MIS]
    push ax
    mov ax, 0xEEEE
    call r3_put
    mov ax, [fs:dword GLIN + M_TAG]
    call r3_put
    pop ax
    ret

;------------------------------------------------------------------------------------------
; V86 mode: CS = 1000h (this image), DS = ES = SS = FS = GS = GSEG
;------------------------------------------------------------------------------------------
%macro PUTG 1
    mov ax, %1
    call g_put
%endmacro

%macro GCHK 2
    cmp %1, %2
    je %%ok
    call g_bad
%%ok:
%endmacro

; GFORM tag, ESP, EFLAGS (POPFD; IOPL stays 3), {instruction}, size: as FORM in real mode
%macro GFORM 5
    PUTG %1
    mov bx, (%2) & 0xFFFF
    sub bx, 2
    mov word [bx], 0xA5A5
    sub bx, 2
    mov word [bx], 0xA5A5
    sub bx, 2
    mov word [bx], 0xA5A5
    mov esp, G_SCR
    push dword %3
    popfd
    mov esp, %2
    %4
    mov [G_RESESP], esp
    mov bx, sp
    mov ax, [bx]
    mov [G_RESLO], ax
    add bx, 2
    mov ax, [bx]
    mov [G_RESHI], ax
    sub bx, 4
    mov ax, [bx]
    mov [G_RESBELOW], ax
    mov esp, G_SAFE
    push dword 0x00000002
    popfd
    mov eax, [G_RESESP]
    call g_put32
    GCHK eax, ((%2) & 0xFFFF0000) | (((%2) - (%5)) & 0xFFFF)
    mov ax, [G_RESLO]
    call g_put
    mov ax, [G_RESHI]
    call g_put
    mov ax, [G_RESBELOW]
    call g_put
    GCHK word [G_RESLO], ((%3) | 0x3002) & 0x7FD7
  %if %5 == 4
    GCHK word [G_RESHI], ((((%3) | 0x3002) & 0x47FD7) >> 16)
  %endif
    GCHK word [G_RESBELOW], 0xA5A5
%endmacro

; GSEQ tag, FLAGS (POPF), {i1}, {i2}, {i3}: as SEQ in real mode (ESP = 5A5A8000h)
%macro GSEQ 5
    PUTG %1
    mov word [G_CASE-2], 0xA5A5
    mov word [G_CASE-4], 0xA5A5
    mov word [G_CASE-6], 0xA5A5
    mov word [G_CASE-8], 0xA5A5
    mov esp, G_SCR
    push word %2
    popf
    mov esp, 0x5A5A0000 + G_CASE
    mov eax, 0x11112222
    mov ebx, 0x33334444
    mov ecx, 0x55556666
    %3
    %4
    %5
    mov [G_RESESP], esp
    mov [G_RESEAX], eax
    mov [G_RESECX], ecx
    mov bx, sp
    mov ax, [bx]
    mov [G_RESLO], ax
    mov ax, [G_CASE-2]
    mov [G_W], ax
    mov ax, [G_CASE-4]
    mov [G_W+2], ax
    mov ax, [G_CASE-6]
    mov [G_W+4], ax
    mov ax, [G_CASE-8]
    mov [G_W+6], ax
    mov esp, G_SAFE
    push dword 0x00000002
    popfd
    mov eax, [G_RESESP]
    call g_put32
    mov eax, [G_RESEAX]
    call g_put32
    mov eax, [G_RESECX]
    call g_put32
    mov ax, [G_RESLO]
    call g_put
    mov ax, [G_W]
    call g_put
    mov ax, [G_W+2]
    call g_put
    mov ax, [G_W+4]
    call g_put
    mov ax, [G_W+6]
    call g_put
%endmacro

; GPAIR tag, FLAGS, EAX, EBX, ECX, EDX (also at G_MEMOP), {writer}, size: as PAIR in real mode
%macro GPAIR 8
    PUTG %1
    mov esp, G_CASE
    push word %2
    popf
    mov edx, %6
    mov [G_MEMOP], edx
    mov eax, %3
    mov ebx, %4
    mov ecx, %5
    %7
  %if %8 == 2
    pushf
  %else
    pushfd
  %endif
    push word %2
    popf
    mov edx, %6
    mov [G_MEMOP], edx
    mov eax, %3
    mov ebx, %4
    mov ecx, %5
    %7
    nop
    nop
    nop
  %if %8 == 2
    pushf
  %else
    pushfd
  %endif
    mov [G_RESESP], esp
    mov eax, [G_CASE-4]
    mov [G_RESEAX], eax
    mov eax, [G_CASE-8]
    mov [G_RESECX], eax
    mov esp, G_SAFE
    push dword 0x00000002
    popfd
  %if %8 == 2
    mov ax, [G_RESEAX+2]
    call g_put
    mov bx, ax
    mov ax, [G_RESEAX]
    call g_put
    GCHK bx, ax
  %else
    mov eax, [G_RESEAX]
    call g_put32
    mov ebx, eax
    mov eax, [G_RESECX]
    call g_put32
    GCHK ebx, eax
  %endif
    mov eax, [G_RESESP]
    GCHK eax, G_CASE - 2 * %8
%endmacro

; GSS tag, ESP, {instruction}: reported (vector, ESP after, the image after a restart at
; SP = 8000h); the frame of a fault is judged by the handler (EIP and ESP of the instruction).
%macro GSS 3
    PUTG %1
    mov word [M_SEEN], 0
    mov dword [M_SITE], %%site
    mov dword [M_ESP], %2
    mov word [M_LEN], %%end - %%site
    mov word [M_FIXSP], G_CASE
    mov word [M_ERR], 0
    mov word [G_RESHI], 0
    mov esp, G_SCR
    push word 0x3CD7
    popf
    mov esp, %2
%%site:
    %3
%%end:
    mov [G_RESESP], esp
    cmp word [M_SEEN], 12
    jne %%noimg
    mov bx, sp
    mov ax, [bx]
    mov [G_RESHI], ax
%%noimg:
    mov esp, G_SAFE
    push dword 0x00000002
    popfd
    mov ax, [M_SEEN]
    call g_put
    mov eax, [G_RESESP]
    call g_put32
    mov ax, [G_RESHI]
    call g_put
%endmacro

; GSAMPLE tag, cycle delay, size: INTR (armed by ring 0) during a chain of CHAIN_N pushes
%macro GSAMPLE 3
    PUTG %1
    mov word [M_INTCNT], 0
    mov esp, G_SCR
    push word 0x3002
    popf
    mov esp, 0x5A5A0000 + G_CASE
    mov ax, 3
    mov bx, %2
    sti
    int 0x30
%%c:
  %if %3 == 2
    times CHAIN_N pushf
  %else
    times CHAIN_N db 0x66, 0x9C
  %endif
%%e:
    cli
    mov [G_RESESP], esp
    mov esp, G_SAFE
    mov ax, [M_INTCNT]
    call g_put
    GCHK ax, 1
    mov eax, [M_INTEFL]
    call g_put32
    GCHK eax, 0x00023202
    mov eax, [M_INTEIP]
    sub eax, %%c
    cmp eax, %%e - %%c
    ja %%out
  %if %3 == 4
    test al, 1
    jnz %%out
  %endif
    shl eax, 1                      ; bytes pushed before the interrupt
    mov ebx, 0x5A5A0000 + G_CASE
    sub ebx, eax
    cmp ebx, [M_INTESP]
    jne %%out
    mov ax, 1
    jmp %%rep
%%out:
    xor ax, ax
%%rep:
    call g_put
    GCHK ax, 1
    xor cx, cx
    mov bx, G_CASE - CHAIN_N * %3
%%img:
    cmp word [bx], 0x3202
    je %%i1
    inc cx
%%i1:
  %if %3 == 4
    cmp word [bx+2], 0
    je %%i2
    inc cx
%%i2:
  %endif
    add bx, %3
    cmp bx, G_CASE
    jb %%img
    mov ax, cx
    call g_put
    GCHK ax, 0
    mov eax, [G_RESESP]
    call g_put32
    GCHK eax, 0x5A5A0000 + G_CASE - CHAIN_N * %3
%endmacro

; GGP tag, ESP, {instruction}: V86 mode at IOPL 0, #GP(0) at the instruction, nothing stored
%macro GGP 3
    PUTG %1
    mov bx, (%2) & 0xFFFF
    sub bx, 2
    mov word [bx], 0xA5A5
    sub bx, 2
    mov word [bx], 0xA5A5
    mov dword [M_SITE], %%site
    mov dword [M_ESP], %2
    mov word [M_LEN], %%end - %%site
    mov word [M_GPCNT], 0
    mov esp, %2
    mov eax, 0x0BADF00D
    add eax, 0
%%site:
    %3
%%end:
    mov [G_RESESP], esp
    mov bx, sp
    sub bx, 2
    mov ax, [bx]
    mov [G_RESLO], ax
    sub bx, 2
    mov ax, [bx]
    mov [G_RESHI], ax
    mov esp, G_SAFE
    mov ax, [M_GPCNT]
    call g_put
    GCHK ax, 1
    mov eax, [G_RESESP]
    call g_put32
    GCHK eax, %2
    mov ax, [G_RESLO]
    call g_put
    GCHK ax, 0xA5A5
    mov ax, [G_RESHI]
    call g_put
    GCHK ax, 0xA5A5
%endmacro

v86_main:
    mov word [M_EXPCS], 0x1000
    mov word [M_EXPSS], GSEG
    mov word [M_ERR], 0
    mov esp, G_SAFE
    PUTG 0x5600

    ; ---- 06xx: the forms ----
    GFORM 0x0601, 0x5A5A8000, 0x00000002, {pushf}, 2
    GFORM 0x0602, 0x5A5A8000, 0xFFFFFEFF, {pushf}, 2
    GFORM 0x0603, 0x5A5A8000, 0xFFFFFEFF, {pushfd}, 4
    GFORM 0x0604, 0x5A5A8000, 0x00040002, {pushfd}, 4
    GFORM 0x0605, 0x5A5A8000, 0x00040CD5, {pushfd}, 4
    GFORM 0x0606, 0x5A5A8000, 0x00000CD7, {db 0xF3, 0x9C}, 2
    GFORM 0x0607, 0x5A5A8000, 0x00000CD7, {db 0x26, 0x9C}, 2
    GFORM 0x0608, 0x5A5A8000, 0x00000CD7, {db 0x67, 0x9C}, 2
    GFORM 0x0609, 0x5A5A8000, 0x00040CD7, {db 0x66, 0x67, 0x9C}, 4
    GFORM 0x060A, 0x5A5A8000, 0x00040CD7, {db 0x2E, 0x66, 0x9C}, 4
    GFORM 0x060B, 0x5A5A8000, 0x00040CD7, {db 0xF3, 0x66, 0x9C}, 4
    GFORM 0x0611, 0x5A5A0000, 0x00000CD7, {pushf}, 2
    GFORM 0x0612, 0x5A5A0000, 0x00040CD7, {pushfd}, 4
    GFORM 0x0613, 0x5A5A0002, 0x00000CD7, {pushf}, 2
    GFORM 0x0614, 0x5A5A0004, 0x00040CD7, {pushfd}, 4
    GFORM 0x0615, 0x5A5AFFFE, 0x00040CD7, {pushfd}, 4
    GFORM 0x0616, 0x00007FFF, 0x00000CD7, {pushf}, 2
    GFORM 0x0617, 0x00007FFF, 0x00040CD7, {pushfd}, 4
    GFORM 0x0621, 0x12340010, 0x00000CD7, {pushf}, 2
    GFORM 0x0622, 0xFFFF0000, 0x00040CD7, {pushfd}, 4

    ; ---- 07xx: sequences (FLAGS 3CD7h) ----
    GSEQ 0x0701, 0x3CD7, {pushf}, {pushf}, {}
    GCHK dword [G_RESESP], 0x5A5A7FFC
    GCHK word [G_W], 0x3CD7
    GCHK word [G_W+2], 0x3CD7
    GSEQ 0x0702, 0x3CD7, {push ax}, {pushf}, {}
    GCHK dword [G_RESESP], 0x5A5A7FFC
    GCHK word [G_W], 0x2222
    GCHK word [G_W+2], 0x3CD7
    GSEQ 0x0703, 0x3CD7, {pushf}, {pop cx}, {}
    GCHK dword [G_RESESP], 0x5A5A8000
    GCHK dword [G_RESECX], 0x55553CD7
    GSEQ 0x0704, 0x3CD7, {pushfd}, {pop ecx}, {}
    GCHK dword [G_RESESP], 0x5A5A8000
    GCHK dword [G_RESECX], 0x00003CD7
    GSEQ 0x0705, 0x3CD7, {pushf}, {popf}, {pushf}
    GCHK dword [G_RESESP], 0x5A5A7FFE
    GCHK word [G_W], 0x3CD7
    GCHK word [G_W+2], 0xA5A5
    GSEQ 0x0706, 0x3CD7, {push word 0x1234}, {pushfd}, {push ax}
    GCHK dword [G_RESESP], 0x5A5A7FF8
    GCHK word [G_W], 0x1234
    GCHK word [G_W+2], 0x0000
    GCHK word [G_W+4], 0x3CD7
    GCHK word [G_W+6], 0x2222
    GSEQ 0x0707, 0x3CD7, {mov sp, G_CASE - 0x10}, {pushf}, {}
    GCHK dword [G_RESESP], 0x5A5A7FEE
    GCHK word [G_RESLO], 0x3CD7
    GSEQ 0x0708, 0x3CD7, {add sp, -8}, {pushf}, {}
    GCHK dword [G_RESESP], 0x5A5A7FF6
    GCHK word [G_RESLO], 0x3C03
    GSEQ 0x0709, 0x3CD7, {mov ax, G_CASE - 0x20}, {mov sp, ax}, {pushfd}
    GCHK dword [G_RESESP], 0x5A5A7FDC
    GCHK word [G_RESLO], 0x3CD7
    GSEQ 0x070A, 0x3CD7, {xchg ax, sp}, {pushf}, {}
    GCHK dword [G_RESESP], 0x5A5A2220
    GCHK dword [G_RESEAX], 0x11118000
    GCHK word [G_RESLO], 0x3CD7
    GSEQ 0x070B, 0x3CD7, {call g_sub_pf}, {g_sub_ret:}, {}
    GCHK dword [G_RESESP], 0x5A5A8000
    GCHK dword [G_RESECX], 0x55553CD7
    GCHK word [G_W], g_sub_ret
    GCHK word [G_W+2], 0x3CD7
    GSEQ 0x070C, 0x3CD7, {pushf}, {push word 0x5678}, {pushfd}
    GCHK dword [G_RESESP], 0x5A5A7FF8
    GCHK word [G_W], 0x3CD7
    GCHK word [G_W+2], 0x5678
    GCHK word [G_W+4], 0x0000
    GCHK word [G_W+6], 0x3CD7
    GSEQ 0x070D, 0x3CD7, {sub esp, 6}, {pushfd}, {}
    GCHK dword [G_RESESP], 0x5A5A7FF6
    GCHK word [G_RESLO], 0x3416
    GSEQ 0x070E, 0x3CD7, {pushfd}, {pushf}, {pushfd}
    GCHK dword [G_RESESP], 0x5A5A7FF6
    GCHK word [G_W], 0x0000
    GCHK word [G_W+2], 0x3CD7
    GCHK word [G_W+4], 0x3CD7
    GCHK word [G_W+6], 0x0000
    GCHK word [G_RESLO], 0x3CD7

    ; ---- 08xx: flag writers right before the push ----
    GPAIR 0x0801, 0x3002, 0x0000007F, 0x00000001, 0, 0, {add al, bl}, 2
    GPAIR 0x0802, 0x3002, 0x0000FFFF, 0x00000001, 0, 0, {add ax, bx}, 2
    GPAIR 0x0803, 0x3002, 0x80000000, 0x00000001, 0, 0, {sub eax, ebx}, 2
    GPAIR 0x0804, 0x3002, 0, 0, 0x1234, 0x1234, {cmp cx, dx}, 2
    GPAIR 0x0805, 0x3003, 0x00007FFF, 0, 0, 0, {inc ax}, 2
    GPAIR 0x0806, 0x3002, 0, 0, 5, 0, {neg cx}, 2
    GPAIR 0x0807, 0x3002, 0x0000F0F0, 0x00000F0F, 0, 0, {and ax, bx}, 2
    GPAIR 0x0808, 0x3002, 0x0000C000, 0, 0, 0, {shl ax, 1}, 2
    GPAIR 0x0809, 0x3003, 0, 2, 0, 0, {rcr bx, 1}, 2
    GPAIR 0x080A, 0x3003, 0x0000FFFF, 0, 0, 0, {adc ax, bx}, 2
    GPAIR 0x080B, 0x3002, 0, 0, 0, 0, {stc}, 2
    GPAIR 0x080C, 0x3003, 0, 0, 0, 0, {cmc}, 2
    GPAIR 0x080D, 0x3002, 0, 0, 0, 0, {std}, 2
    GPAIR 0x080E, 0x3002, 0x0000D500, 0, 0, 0, {sahf}, 2
    GPAIR 0x080F, 0x3002, 0x00004000, 4, 0, 0, {imul bx}, 2
    GPAIR 0x0810, 0x3002, 0x00000008, 0, 0, 0, {bt ax, 3}, 2
    GPAIR 0x0811, 0x3002, 0x00001234, 0, 0x1234, 0x5678, {cmpxchg cx, dx}, 2
    GPAIR 0x0812, 0x3002, 0x00007FFF, 0, 0, 1, {add ax, [G_MEMOP]}, 2
    GPAIR 0x0813, 0x3002, 0x00001234, 0, 0, 0x1234, {cmp [G_MEMOP], ax}, 2
    GPAIR 0x0814, 0x3002, 0, 1, 0, 0xFFFF, {add [G_MEMOP], bx}, 2
    GPAIR 0x0815, 0x3002, 0, 0, 0, 0x7FFF, {inc word [G_MEMOP]}, 2
    GPAIR 0x0816, 0x3202, 0, 0, 0, 0, {cli}, 2
    GPAIR 0x0817, 0x3002, 0, 0, 0, 0, {sti}, 2
    GPAIR 0x0818, 0x3002, 0x7FFFFFFF, 1, 0, 0, {add eax, ebx}, 4
    GPAIR 0x0819, 0x3002, 0x0000D500, 0, 0, 0, {sahf}, 4
    GPAIR 0x081A, 0x3002, 0, 0, 0, 0x12345678, {cmp edx, [G_MEMOP]}, 4
    GPAIR 0x081B, 0x3002, 0, 0, 0x80000000, 0, {neg ecx}, 4

    ; ---- 09xx: POPF / POPFD / IRET right before the push ----
    PUTG 0x0901
    mov esp, 0x5A5A0000 + G_CASE
    push word 0x3CD7
    popf
    pushf
    mov [G_RESESP], esp
    mov ax, [G_CASE-2]
    mov [G_RESLO], ax
    mov esp, G_SAFE
    push dword 0x00000002
    popfd
    mov eax, [G_RESESP]
    call g_put32
    GCHK eax, 0x5A5A7FFE
    mov ax, [G_RESLO]
    call g_put
    GCHK ax, 0x3CD7

    PUTG 0x0902
    mov esp, 0x5A5A0000 + G_CASE
    push dword 0x00040CD7
    popfd
    pushfd
    mov [G_RESESP], esp
    mov eax, [G_CASE-4]
    mov [G_RESEAX], eax
    mov esp, G_SAFE
    push dword 0x00000002
    popfd
    mov eax, [G_RESESP]
    call g_put32
    GCHK eax, 0x5A5A7FFC
    mov eax, [G_RESEAX]
    call g_put32
    GCHK eax, 0x00043CD7

    PUTG 0x0903
    mov esp, 0x5A5A0000 + G_CASE
    push word 0x0CD7
    push cs
    push word g9_after
    iret
g9_after:
    pushf
    mov [G_RESESP], esp
    mov ax, [G_CASE-2]
    mov [G_RESLO], ax
    mov esp, G_SAFE
    push dword 0x00000002
    popfd
    mov eax, [G_RESESP]
    call g_put32
    GCHK eax, 0x5A5A7FFE
    mov ax, [G_RESLO]
    call g_put
    GCHK ax, 0x3CD7

    ; ---- 0Axx: #SS on the store (reported; the handler judges the frame) ----
    GSS 0x0A01, 0x5A5A0001, {pushf}
    GSS 0x0A02, 0x5A5A0002, {pushfd}
    GSS 0x0A03, 0x5A5A0003, {pushfd}

    ; ---- 0Bxx: #PF on the store ----
    PUTG 0x0B01                     ; PUSHF onto a page not present, a PUSHF behind it
    mov ax, 2
    mov bx, 0x31
    int 0x30
    mov word [M_SEEN], 0
    mov dword [M_SITE], gpf1_site
    mov dword [M_ESP], 0x5A5A2000
    mov dword [M_CR2], 0x00031FFE
    mov word [M_ERR], 6
    mov esp, G_SCR
    push word 0x3CD7
    popf
    mov esp, 0x5A5A2000
gpf1_site:
    pushf
    pushf
    mov [G_RESESP], esp
    mov esp, G_SAFE
    mov ax, [M_SEEN]
    call g_put
    GCHK ax, 14
    mov eax, [G_RESESP]
    call g_put32
    GCHK eax, 0x5A5A1FFC
    mov ax, [0x1FFE]
    call g_put
    GCHK ax, 0x3CD7
    mov ax, [0x1FFC]
    call g_put
    GCHK ax, 0x3CD7

    PUTG 0x0B02                     ; a PUSHF that fits, then one onto the page not present
    mov ax, 2
    mov bx, 0x32
    int 0x30
    mov word [M_SEEN], 0
    mov dword [M_SITE], gpf2_site
    mov dword [M_ESP], 0x5A5A3000
    mov dword [M_CR2], 0x00032FFE
    mov word [M_ERR], 6
    mov esp, G_SCR
    push word 0x3CD7
    popf
    mov esp, 0x5A5A3002
    pushf
gpf2_site:
    pushf
    mov [G_RESESP], esp
    mov esp, G_SAFE
    mov ax, [M_SEEN]
    call g_put
    GCHK ax, 14
    mov eax, [G_RESESP]
    call g_put32
    GCHK eax, 0x5A5A2FFE
    mov ax, [0x3000]
    call g_put
    GCHK ax, 0x3CD7
    mov ax, [0x2FFE]
    call g_put
    GCHK ax, 0x3CD7

    PUTG 0x0B03                     ; PUSHFD across two pages, the second not present
    mov ax, 2
    mov bx, 0x34
    int 0x30
    mov word [M_SEEN], 0
    mov dword [M_SITE], gpf3_site
    mov dword [M_ESP], 0x5A5A4002
    mov dword [M_CR2], 0xFFFFFFFF   ; reported only
    mov word [M_ERR], 6
    mov esp, G_SCR
    push dword 0x00040CD7
    popfd
    mov esp, 0x5A5A4002
gpf3_site:
    pushfd
    mov [G_RESESP], esp
    mov esp, G_SAFE
    push dword 0x00000002
    popfd
    mov ax, [M_SEEN]
    call g_put
    GCHK ax, 14
    mov eax, [G_RESESP]
    call g_put32
    GCHK eax, 0x5A5A3FFE
    mov eax, [0x3FFE]
    call g_put32
    GCHK eax, 0x00043CD7

    PUTG 0x0B04                     ; PUSHFD across two pages, the first not present
    mov ax, 2
    mov bx, 0x34
    int 0x30
    mov word [M_SEEN], 0
    mov dword [M_SITE], gpf4_site
    mov dword [M_ESP], 0x5A5A5002
    mov dword [M_CR2], 0xFFFFFFFF   ; reported only
    mov word [M_ERR], 6
    mov esp, G_SCR
    push dword 0x00040CD7
    popfd
    mov esp, 0x5A5A5002
gpf4_site:
    pushfd
    mov [G_RESESP], esp
    mov esp, G_SAFE
    push dword 0x00000002
    popfd
    mov ax, [M_SEEN]
    call g_put
    GCHK ax, 14
    mov eax, [G_RESESP]
    call g_put32
    GCHK eax, 0x5A5A4FFE
    mov eax, [0x4FFE]
    call g_put32
    GCHK eax, 0x00043CD7
    mov word [M_ERR], 0

    ; ---- 0Cxx: INTR during a chain ----
    GSAMPLE 0x0C01, 150, 2
    GSAMPLE 0x0C02, 333, 2
    GSAMPLE 0x0C03, 241, 4

    ; ---- 0Dxx: timing (cycle stamps by ring 0, the counts to port 80h only) ----
    PUTG 0x0D01
    mov ax, 4
    mov bx, 0
    int 0x30
    mov esp, 0x5A5A0000 + G_CASE
    times 512 pushf
    mov ax, 4
    mov bx, 1
    int 0x30
    mov esp, 0x5A5A0000 + G_CASE
    times 512 db 0x66, 0x9C
    mov ax, 4
    mov bx, 2
    int 0x30
    mov esp, G_SAFE

    mov ax, 1                       ; end of the phase
    int 0x30
    jmp $

g_sub_pf:                           ; GSEQ 070Bh
    pushf
    pop cx
    ret

v86_iopl0:
    mov word [M_EXPCS], 0x1000
    mov word [M_EXPSS], GSEG
    mov word [M_ERR], 0
    mov esp, G_SAFE
    PUTG 0x5700
    GGP 0x0E01, 0x5A5A8000, {pushf}
    GGP 0x0E02, 0x5A5A8000, {pushfd}
    GGP 0x0E03, 0x5A5A8000, {db 0x66, 0x67, 0x9C}
    GGP 0x0E04, 0x5A5A8000, {db 0x26, 0x9C}
    GGP 0x0E05, 0x5A5A8000, {db 0xF3, 0x66, 0x9C}
    GGP 0x0E06, 0x5A5A0000, {pushf}
    GGP 0x0E07, 0x12340010, {pushfd}
    GGP 0x0E08, 0x5A5A8000, {cli}
    GGP 0x0E09, 0x5A5A8000, {sti}
    GGP 0x0E0A, 0x5A5A8000, {db 0x66, 0xFA}
    GGP 0x0E0B, 0x5A5A8000, {db 0x26, 0xFB}
    PUTG 0x0E11                     ; PUSH right before the PUSHF: the frame names the PUSHF
    mov word [M_GPCNT], 0
    mov dword [M_SITE], gpp_site
    mov dword [M_ESP], 0x5A5A7FFE
    mov word [M_LEN], 1
    mov esp, 0x5A5A8000
    mov ax, 0x4321
    push ax
gpp_site:
    pushf
    mov [G_RESESP], esp
    mov esp, G_SAFE
    mov ax, [M_GPCNT]
    call g_put
    GCHK ax, 1
    mov eax, [G_RESESP]
    call g_put32
    GCHK eax, 0x5A5A7FFE
    mov ax, [G_CASE-2]
    call g_put
    GCHK ax, 0x4321
    int 0x30                        ; #GP: the end of the phase
    jmp $

g_put:                              ; AX -> the records (DS = GSEG)
    push di
    mov di, [M_PTR]
    mov [di], ax
    add word [M_PTR], 2
    pop di
    ret
g_put32:
    call g_put
    ror eax, 16
    call g_put
    ror eax, 16
    ret
g_bad:
    inc word [M_MIS]
    push ax
    push bp
    mov bp, sp
    mov ax, 0xEEEE
    call g_put
    mov ax, [bp+4]
    call g_put
    pop bp
    pop ax
    ret

;------------------------------------------------------------------------------------------
; tables
;------------------------------------------------------------------------------------------
align 8
gdt:
    dq 0
    dq 0x00CF9B010000FFFF           ; 08: ring-0 code, 32-bit, base 10000h, 4 GB
    dq 0x00CF93000000FFFF           ; 10: ring-0 data, flat
    dq 0x0000FB010000FFFF           ; 18: ring-3 code, 16-bit, base 10000h, 64 KB
    dq 0x0000F3040000FFFF           ; 20: ring-3 data, 16-bit, base 40000h, 64 KB
    dq 0x00CFF3000000FFFF           ; 28: ring-3 data, flat, 32-bit
    dw 0x0067                       ; 30: 386 TSS, base 10000h + tss
    dw tss
    db 0x01
    db 0x89
    db 0x00
    db 0x00
gdt_end:

gdt_desc:
    dw gdt_end - gdt - 1
    dd CODE_BASE + gdt

%macro GATE 2                       ; handler, attributes
    dw %1
    dw SEL_CODE0
    db 0
    db %2
    dw 0
%endmacro

align 8
idt:
%assign v 0
%rep 0x31
  %if v == 12
    GATE isr_ss, 0x8E
  %elif v == 13
    GATE isr_gp, 0x8E
  %elif v == 14
    GATE isr_pf, 0x8E
  %elif v == INTR_VEC
    GATE isr_intr, 0x8E
  %elif v == 0x30
    GATE isr_svc, 0xEE
  %else
    GATE isr_other, 0x8E
  %endif
  %assign v v+1
%endrep
idt_end:

idt_desc:
    dw idt_end - idt - 1
    dd CODE_BASE + idt

align 4
tss:
    dd 0                            ; back link
    dd RING0_TOP                    ; ESP0
    dd SEL_DATA0                    ; SS0
    times 22 dd 0
    dw 0                            ; T
    dw 104                          ; I/O map base beyond the limit: no I/O bitmap

align 4
r0_next: dd 0
