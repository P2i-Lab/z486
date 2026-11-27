; p2i_strrd_cpl3.asm - P2i Lab: MOVS and CMPS page faults at CPL 3 (lot r1, change "strrd",
; edit_r1_strrd.py, timing study 6 str-p1)
;
; Ring-3 string instructions whose read finds a supervisor page: the read's translation fails
; for its privilege (registered with the read, ucrd_cpl_r) either at the page walk (TLB empty) or
; at the resolve (the TLB holds the supervisor entry, loaded by a ring-0 read just before). The
; changed core lets the word after the read run in the resolve cycle first; the #PF that follows
; must be the same: error code 5 (present, read, user) or 7 for a write to a read-only page
; (Intel i486 PRM 9.9 #PF and 4.6 page-level protection), CR2, the string instruction's EIP,
; ECX / ESI / EDI of the faulting element, EFLAGS of the last completed one. The ring-0 handler
; gives the page U, W and P back and returns; the instruction restarts and completes.
; Ring 3 asks ring 0 to change a page with INT 30h (EAX = 1: clear U, 2: clear W, 3: clear U and
; read the page at ring 0 so that the TLB holds its supervisor entry; EBX = page number).
; Sent to port E4 (none of it depends on timing): at each fault FA00cc0E, CR2, error code, EIP,
; ECX, ESI, EDI, EFLAGS & 0CD5h; at case end 5A0000cc, ECX, ESI, EDI, EFLAGS & 0CD5h, the number
; of faults, a copy's mismatch count; last 5AFFFFFF and the fail mask.
;   01 REP MOVSD, S page 41h supervisor (TLB empty), element 4
;   02 REP MOVSD, S page 43h supervisor and in the TLB, element 2
;   03 REPE CMPSD, S page 45h supervisor: element 2's second read (DS:ESI)
;   04 REPE CMPSW, D page 57h supervisor and in the TLB: element 2's first read (ES:EDI)
;   05 MOVSB, S page 47h supervisor
;   06 REP MOVSD, D page 5Ah read-only: element 2's write (error code 7)
;   07 REP MOVSD, 1024 dwords, no fault (pages differ: the changed path at CPL 3)
; Status port E0: 01 when the fail mask is 0, FFh otherwise.

BITS 32
ORG 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
TIME_PORT   equ 0x80
CYCLE_PORT  equ 0xFC
FLAGMASK    equ 0x0CD5
CODE_BASE   equ 0x00010000
PT_BASE     equ 0x00001000
SEL_CODE0   equ 0x08
SEL_DATA0   equ 0x10
SEL_CODE3   equ 0x1B                    ; 18h | RPL 3
SEL_DATA3   equ 0x23                    ; 20h | RPL 3
SEL_TSS     equ 0x28
STACK0_TOP  equ 0x3A000
STACK3_TOP  equ 0x3C000
VAR         equ 0x00030000
V_FAIL      equ VAR + 0x00
V_CASE      equ VAR + 0x04
V_NFAULT    equ VAR + 0x08
V_EXPV      equ VAR + 0x0C
V_ECR2      equ VAR + 0x10
V_EERR      equ VAR + 0x14
V_EEIP      equ VAR + 0x18
V_EECX      equ VAR + 0x1C
V_EESI      equ VAR + 0x20
V_EEDI      equ VAR + 0x24
V_EFL       equ VAR + 0x28
V_CHK       equ VAR + 0x2C
V_T0        equ VAR + 0x30

align 8
gdt:
    dq 0
    dq 0x00cf9b010000ffff               ; 08: ring-0 code, base 10000h
    dq 0x00cf93000000ffff               ; 10: ring-0 data, flat
    dq 0x00cffb010000ffff               ; 18: ring-3 code, base 10000h
    dq 0x00cff3000000ffff               ; 20: ring-3 data, flat
    dw 0x0067                           ; 28: 386 TSS, base 10000h + tss386
    dw tss386
    db 0x01
    db 0x89
    db 0x00
    db 0x00
gdt_end:
gdt_desc:
    dw gdt_end - gdt - 1
    dd CODE_BASE + gdt

align 8
idt:
    times 13 dq 0
    dw gp_handler, SEL_CODE0, 0x8E00, 0     ; 0D
    dw pf_handler, SEL_CODE0, 0x8E00, 0     ; 0E
    times 0x30 - 15 dq 0
    dw sys_handler, SEL_CODE0, 0xEE00, 0    ; 30: DPL 3 interrupt gate
idt_end:
idt_desc:
    dw idt_end - idt - 1
    dd CODE_BASE + idt

align 4
tss386:
    dd 0
    dd STACK0_TOP                       ; ESP0
    dd SEL_DATA0                        ; SS0
    times 23 dd 0

%macro SETF 1
    push dword %1
    popfd
%endmacro

%macro TSTART 0
    push eax
    in eax, CYCLE_PORT
    mov [ss:V_T0], eax
    pop eax
%endmacro

%macro TSTOP 1
    pushfd
    push eax
    in eax, CYCLE_PORT
    sub eax, [ss:V_T0]
    push eax
    mov eax, 0x7A000000 + %1
    out TIME_PORT, eax
    pop eax
    out TIME_PORT, eax
    pop eax
    popfd
%endmacro

%macro EXPF 9
    mov dword [ss:V_CASE], %1
    mov dword [ss:V_EXPV], %2
    mov dword [ss:V_ECR2], %3
    mov dword [ss:V_EERR], %4
    mov dword [ss:V_EEIP], %5
    mov dword [ss:V_EECX], %6
    mov dword [ss:V_EESI], %7
    mov dword [ss:V_EEDI], %8
    mov dword [ss:V_EFL], %9
    mov dword [ss:V_CHK], 1
    mov dword [ss:V_NFAULT], 0
%endmacro

%macro NOFAULT 1
    mov dword [ss:V_CASE], %1
    mov dword [ss:V_EXPV], 0
    mov dword [ss:V_CHK], 1
    mov dword [ss:V_NFAULT], 0
%endmacro

%macro CASEEND 6
    pushfd
    pop edx
    and edx, FLAGMASK
    mov eax, 0x5A000000 + %1
    out DATA_PORT, eax
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, esi
    out DATA_PORT, eax
    mov eax, edi
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, [ss:V_NFAULT]
    out DATA_PORT, eax
    cmp ecx, %2
    jne %%bad
    cmp esi, %3
    jne %%bad
    cmp edi, %4
    jne %%bad
    cmp edx, %5
    jne %%bad
    cmp dword [ss:V_NFAULT], %6
    jne %%bad
    jmp %%ok
%%bad:
    or dword [ss:V_FAIL], (1 << (%1))
%%ok:
%endmacro

%macro CMPCOPY 4
    mov esi, %1
    mov edi, %2
    mov ecx, %3
    call cmp_dwords
    mov eax, edx
    out DATA_PORT, eax
    test edx, edx
    jz %%ok
    or dword [ss:V_FAIL], (1 << (%4))
%%ok:
%endmacro

%macro COPY 3
    mov esi, %1
    mov edi, %2
    mov ecx, %3
    call copy_dwords
%endmacro

%macro SYS 2                        ; ring-0 service %1 on page %2
    mov eax, %1
    mov ebx, %2
    int 0x30
%endmacro

times 0x400 - ($ - $$) db 0x90
start:                                  ; the bench starts here (eip 400h)
    cli
    cld
    lgdt [cs:gdt_desc]
    lidt [cs:idt_desc]
    mov ax, SEL_DATA0
    mov ss, ax
    mov ds, ax
    mov es, ax
    mov esp, STACK0_TOP
    mov dword [ss:V_FAIL], 0
    mov dword [ss:V_CASE], 0
    mov dword [ss:V_EXPV], 0
    mov dword [ss:V_CHK], 1
    mov dword [ss:V_NFAULT], 0
    mov edi, 0x40000                    ; sources: pages 40h-4Fh
    mov ecx, 16384
    mov eax, 0x7F4A7C15
    call fill_dwords
    mov ax, SEL_TSS
    ltr ax
    push dword SEL_DATA3                ; to ring 3: SS, ESP, EFLAGS (IOPL 3), CS, EIP
    push dword STACK3_TOP
    push dword 0x00003002
    push dword SEL_CODE3
    push dword ring3
    iretd

ring3:
    mov ax, SEL_DATA3
    mov ds, ax
    mov es, ax

; ---- 01: REP MOVSD, 16 dwords 40FF0h -> 50000h, S page 41h supervisor (TLB empty): element 4 ----
    SYS 1, 0x41
    EXPF 1, 14, 0x41000, 5, c01, 12, 0x41000, 0x50010, 0
    mov esi, 0x40FF0
    mov edi, 0x50000
    mov ecx, 16
    SETF 0x00003002
    TSTART
c01: rep movsd
    TSTOP 1
    CASEEND 1, 0, 0x41030, 0x50040, 0, 1
    CMPCOPY 0x40FF0, 0x50000, 16, 1

; ---- 02: REP MOVSD, 8 dwords 42FF8h -> 52000h, S page 43h supervisor and in the TLB: element 2 ----
    SYS 3, 0x43
    EXPF 2, 14, 0x43000, 5, c02, 6, 0x43000, 0x52008, 0
    mov esi, 0x42FF8
    mov edi, 0x52000
    mov ecx, 8
    SETF 0x00003002
    TSTART
c02: rep movsd
    TSTOP 2
    CASEEND 2, 0, 0x43018, 0x52020, 0, 1
    CMPCOPY 0x42FF8, 0x52000, 8, 2

; ---- 03: REPE CMPSD, 6 equal dwords 44FF8h / 54000h, S page 45h supervisor: element 2's
;          second read ----
    COPY 0x44FF8, 0x54000, 6
    SYS 1, 0x45
    EXPF 3, 14, 0x45000, 5, c03, 4, 0x45000, 0x54008, 0x0044
    mov esi, 0x44FF8
    mov edi, 0x54000
    mov ecx, 6
    SETF 0x00003002
    TSTART
c03: repe cmpsd
    TSTOP 3
    CASEEND 3, 0, 0x45010, 0x54018, 0x0044, 1

; ---- 04: REPE CMPSW, 6 equal words 46000h / 56FFCh, D page 57h supervisor and in the TLB:
;          element 2's first read (ES:EDI) ----
    COPY 0x46000, 0x56FFC, 3
    SYS 3, 0x57
    EXPF 4, 14, 0x57000, 5, c04, 4, 0x46004, 0x57000, 0x0044
    mov esi, 0x46000
    mov edi, 0x56FFC
    mov ecx, 6
    SETF 0x00003002
    TSTART
c04: repe cmpsw
    TSTOP 4
    CASEEND 4, 0, 0x4600C, 0x57008, 0x0044, 1

; ---- 05: MOVSB 47000h -> 58000h, S page 47h supervisor ----
    SYS 1, 0x47
    EXPF 5, 14, 0x47000, 5, c05, 0x0BADF00D, 0x47000, 0x58000, 0
    mov esi, 0x47000
    mov edi, 0x58000
    mov ecx, 0x0BADF00D
    SETF 0x00003002
c05: movsb
    CASEEND 5, 0x0BADF00D, 0x47001, 0x58001, 0, 1
    mov al, [ss:0x47000]
    cmp al, [ss:0x58000]
    je c05_ok
    or dword [ss:V_FAIL], (1 << 5)
c05_ok:

; ---- 06: REP MOVSD, 8 dwords 48000h -> 59FF8h, D page 5Ah read-only: element 2's write ----
    SYS 2, 0x5A
    EXPF 6, 14, 0x5A000, 7, c06, 6, 0x48008, 0x5A000, 0
    mov esi, 0x48000
    mov edi, 0x59FF8
    mov ecx, 8
    SETF 0x00003002
    TSTART
c06: rep movsd
    TSTOP 6
    CASEEND 6, 0, 0x48020, 0x5A018, 0, 1
    CMPCOPY 0x48000, 0x59FF8, 8, 6

; ---- 07: REP MOVSD, 1024 dwords 4B000h -> 5B000h, no fault ----
    NOFAULT 7
    mov esi, 0x4B000
    mov edi, 0x5B000
    mov ecx, 1024
    SETF 0x00003002
    TSTART
    rep movsd
    TSTOP 7
    CASEEND 7, 0, 0x4C000, 0x5C000, 0, 0
    CMPCOPY 0x4B000, 0x5B000, 1024, 7

; ---- end (ring 3: no HLT) ----
    mov dword [ss:V_EXPV], 0
    mov eax, 0x5AFFFFFF
    out DATA_PORT, eax
    mov eax, [ss:V_FAIL]
    out DATA_PORT, eax
    test eax, eax
    jnz failed
    mov al, 0x01
    out STATUS_PORT, al
    jmp $
failed:
    mov al, 0xFF
    out STATUS_PORT, al
    jmp $

; ---- INT 30h (ring 3 -> 0): EAX = 1 clear U, 2 clear W, 3 clear U and read the page; EBX = page ----
sys_handler:
    push eax
    push ebx
    push edx
    mov edx, ebx
    shl edx, 12
    cmp eax, 2
    je .clear_w
    and dword [ss:PT_BASE + ebx * 4], 0xFFFFFFFB
    invlpg [ss:edx]
    cmp eax, 3
    jne .done
    mov eax, [ss:edx]                   ; supervisor read: the TLB holds the page, U = 0
    jmp .done
.clear_w:
    and dword [ss:PT_BASE + ebx * 4], 0xFFFFFFFD
    invlpg [ss:edx]
.done:
    pop edx
    pop ebx
    pop eax
    iretd

; ---- #PF (from ring 3): [esp] error code, EIP, CS, EFLAGS, ESP, SS ----
pf_handler:
    push eax
    push ebx
    push edx
    inc dword [ss:V_NFAULT]
    cmp dword [ss:V_NFAULT], 8
    ja runaway0
    mov eax, [ss:V_CASE]
    shl eax, 8
    or eax, 0xFA00000E
    out DATA_PORT, eax
    mov ebx, cr2
    mov eax, ebx
    out DATA_PORT, eax
    call send_frame
    lea eax, [esp + 12]
    mov edx, 14
    call judge
    shr ebx, 12                         ; the page gets P, W and U back
    or dword [ss:PT_BASE + ebx * 4], 7
    shl ebx, 12
    invlpg [ss:ebx]
    pop edx
    pop ebx
    pop eax
    add esp, 4
    iretd

; ---- #GP: never expected ----
gp_handler:
    mov eax, 0xFA00000D
    out DATA_PORT, eax
    mov eax, [esp + 4]
    out DATA_PORT, eax
runaway0:
    mov eax, 0x5AEEEEEE
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

send_frame:
    mov eax, [esp + 16]
    out DATA_PORT, eax
    mov eax, [esp + 20]
    out DATA_PORT, eax
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, esi
    out DATA_PORT, eax
    mov eax, edi
    out DATA_PORT, eax
    mov eax, [esp + 28]
    and eax, FLAGMASK
    out DATA_PORT, eax
    ret

judge:
    cmp dword [ss:V_CHK], 0
    je .done
    mov dword [ss:V_CHK], 0
    cmp edx, [ss:V_EXPV]
    jne .bad
    cmp dword [ss:V_ECR2], -1
    je .cr2_ok
    cmp ebx, [ss:V_ECR2]
    jne .bad
.cr2_ok:
    push edx
    mov edx, [ss:eax]
    cmp edx, [ss:V_EERR]
    jne .bad_pop
    mov edx, [ss:eax + 4]
    cmp edx, [ss:V_EEIP]
    jne .bad_pop
    mov edx, [ss:eax + 12]
    and edx, FLAGMASK
    cmp edx, [ss:V_EFL]
    jne .bad_pop
    pop edx
    cmp ecx, [ss:V_EECX]
    jne .bad
    cmp esi, [ss:V_EESI]
    jne .bad
    cmp edi, [ss:V_EEDI]
    jne .bad
.done:
    ret
.bad_pop:
    pop edx
.bad:
    push eax
    push ecx
    mov ecx, [ss:V_CASE]
    mov eax, 1
    shl eax, cl
    or [ss:V_FAIL], eax
    pop ecx
    pop eax
    ret

fill_dwords:
    mov [ss:edi], eax
    add eax, 0x9E3779B9
    rol eax, 5
    add edi, 4
    dec ecx
    jnz fill_dwords
    ret

copy_dwords:
    mov eax, [ss:esi]
    mov [ss:edi], eax
    add esi, 4
    add edi, 4
    dec ecx
    jnz copy_dwords
    ret

cmp_dwords:
    xor edx, edx
.loop:
    mov eax, [ss:esi]
    cmp eax, [ss:edi]
    je .same
    inc edx
.same:
    add esi, 4
    add edi, 4
    dec ecx
    jnz .loop
    ret
