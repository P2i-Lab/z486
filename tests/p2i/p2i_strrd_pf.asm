; p2i_strrd_pf.asm - P2i Lab: MOVS and CMPS faults with paging, CPL 0 (lot r1, change "strrd",
; edit_r1_strrd.py, timing study 6 str-p1)
;
; The changed core lets the word after a MOVS / CMPS read run in the read's resolve cycle before
; the read's translation is known. A read that then misses the TLB, finds a page not present, or
; reads the VGA page takes the slow path as before; a page fault that follows must find the same
; state as on base7. Every case here faults between elements (or on the only element) and checks
; what the 486 defines (Intel i486 PRM, chapter 9 #PF / #GP and the REP prefix): the frame's EIP
; is the string instruction (its first prefix), ECX / ESI / EDI those of the faulting element,
; EFLAGS those of the last completed element, CR2 the faulting linear address, error code 0
; (read, not present) or 2 (write, not present), #GP(0) for a segment limit. The handler maps the
; page (or restores a flat DS / ES for #GP) and returns: the instruction restarts and completes.
; Sent to port E4 (none of it depends on timing):
;   at each fault  FA00ccvv (case cc, vector vv), CR2 (0 for #GP), error code, EIP, ECX, ESI,
;                  EDI, EFLAGS & 0CD5h
;   at case end    5A0000cc, ECX, ESI, EDI, EFLAGS & 0CD5h, the number of faults, and for a
;                  copy the mismatch count
;   last           5AFFFFFF, the fail mask (bit cc: case cc wrong)
; Cases (S = source, D = destination; pages are 4K, identity-mapped, supervisor, writable):
;   01 REP MOVSD, S page 41h absent at element 10        10 CMPSD, D page 5Fh absent
;   02 REP MOVSD, D page 53h absent at element 7 (write)  11 CMPSW, S page 4Eh absent
;   03 REP MOVSB, S page 44h absent at element 5         12 REP MOVSD, S present, not in the TLB
;   04 STD, REP MOVSW, S page 45h absent at element 4    13 VGA source page (A0000h), no fault
;   05 MOVSW, S page 47h absent                          14 REP MOVSB, VGA page A1000h absent
;   06 MOVSD, D page 58h absent (write)                  15 REP MOVSD, DS limit 48FFFh (#GP)
;   07 REPE CMPSW, D page 5Ah absent (the first read)    16 REP MOVSD, ES limit 48FFFh (#GP)
;   08 REPE CMPSD, S page 4Ah absent (the second read)   17 REPE CMPSD, DS limit (#GP)
;   09 REPE CMPSB, both pages absent (two faults; the first one's CR2 is the core's read order,
;      reported, not judged)
; The bench reads physical A0000h-A1FFFh at 20000h-21FFFh (its memory wraps); case 13's data
; compare is reported, not judged. Cycle counts go to port 80h (not compared).
; Status port E0: 01 when the fail mask is 0, FFh otherwise.

BITS 32
ORG 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
TIME_PORT   equ 0x80
CYCLE_PORT  equ 0xFC
FLAGMASK    equ 0x0CD5
CODE_BASE   equ 0x00010000
PT_BASE     equ 0x00001000              ; page table of linear 0-3FFFFFh (cr3 = 0)
VAR         equ 0x00030000
V_FAIL      equ VAR + 0x00
V_CASE      equ VAR + 0x04
V_NFAULT    equ VAR + 0x08
V_EXPV      equ VAR + 0x0C              ; expected vector (0: no fault expected)
V_ECR2      equ VAR + 0x10              ; -1: not judged
V_EERR      equ VAR + 0x14
V_EEIP      equ VAR + 0x18
V_EECX      equ VAR + 0x1C
V_EESI      equ VAR + 0x20
V_EEDI      equ VAR + 0x24
V_EFL       equ VAR + 0x28
V_CHK       equ VAR + 0x2C              ; 1: judge the next fault
V_T0        equ VAR + 0x30

align 8
gdt:
    dq 0
    dq 0x00cf9b010000ffff               ; 08: code, base 10000h, 4 GB, 32-bit
    dq 0x00cf93000000ffff               ; 10: data, base 0, 4 GB
    dq 0x0044930000008fff               ; 18: data, base 0, limit 48FFFh (bytes), 32-bit
gdt_end:
gdt_desc:
    dw gdt_end - gdt - 1
    dd CODE_BASE + gdt

align 8
idt:
    times 13 dq 0
    dw gp_handler, 0x0008, 0x8E00, 0    ; 0D: #GP
    dw pf_handler, 0x0008, 0x8E00, 0    ; 0E: #PF
idt_end:
idt_desc:
    dw idt_end - idt - 1
    dd CODE_BASE + idt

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

%macro EXPF 9                       ; case, vector, CR2 (-1: not judged), error, EIP, ECX, ESI, EDI, flags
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

%macro CASEEND 6                    ; case, ECX, ESI, EDI, flags, faults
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

%macro CMPCOPY 4                    ; S, D, dwords, case (bit, or -1: reported only)
    mov esi, %1
    mov edi, %2
    mov ecx, %3
    call cmp_dwords
    mov eax, edx
    out DATA_PORT, eax
%if (%4) >= 0
    test edx, edx
    jz %%ok
    or dword [ss:V_FAIL], (1 << (%4))
%%ok:
%endif
%endmacro

%macro FILL 3                       ; start, dwords, seed
    mov edi, %1
    mov ecx, %2
    mov eax, %3
    call fill_dwords
%endmacro

%macro COPY 3                       ; S, D, dwords (plain loads and stores)
    mov esi, %1
    mov edi, %2
    mov ecx, %3
    call copy_dwords
%endmacro

%macro ABSENT 1                     ; page %1 not present
    and dword [ss:PT_BASE + (%1) * 4], 0xFFFFFFFE
    invlpg [ss:(%1) << 12]
%endmacro

%macro SETPTE 2                     ; page %1's entry <- %2
    mov dword [ss:PT_BASE + (%1) * 4], %2
    invlpg [ss:(%1) << 12]
%endmacro

times 0x200 - ($ - $$) db 0x90
start:
    cli
    cld
    lgdt [cs:gdt_desc]
    lidt [cs:idt_desc]
    mov esp, 0x38000
    mov dword [ss:V_FAIL], 0
    mov dword [ss:V_CASE], 0
    mov dword [ss:V_EXPV], 0
    mov dword [ss:V_CHK], 1
    mov dword [ss:V_NFAULT], 0
    FILL 0x40000, 16384, 0x31415926     ; sources: pages 40h-4Fh
    FILL 0x20000, 2048, 0x27182818      ; behind the VGA window: pages 20h-21h
    FILL 0x6B000, 1024, 0x16180339      ; page 6Bh

; ---- 01: REP MOVSD, 64 dwords 40FD8h -> 50000h, S page 41h absent: element 10 faults ----
    ABSENT 0x41
    EXPF 1, 14, 0x41000, 0, c01, 54, 0x41000, 0x50028, 0
    mov esi, 0x40FD8
    mov edi, 0x50000
    mov ecx, 64
    SETF 0x00000002
    TSTART
c01: rep movsd
    TSTOP 1
    CASEEND 1, 0, 0x410D8, 0x50100, 0, 1
    CMPCOPY 0x40FD8, 0x50000, 64, 1

; ---- 02: REP MOVSD, 32 dwords 42000h -> 52FE4h, D page 53h absent: element 7's write ----
    ABSENT 0x53
    EXPF 2, 14, 0x53000, 2, c02, 25, 0x4201C, 0x53000, 0
    mov esi, 0x42000
    mov edi, 0x52FE4
    mov ecx, 32
    SETF 0x00000002
    TSTART
c02: rep movsd
    TSTOP 2
    CASEEND 2, 0, 0x42080, 0x53064, 0, 1
    CMPCOPY 0x42000, 0x52FE4, 32, 2

; ---- 03: REP MOVSB, 20 bytes 43FFBh -> 54000h, S page 44h absent: element 5 ----
    ABSENT 0x44
    EXPF 3, 14, 0x44000, 0, c03, 15, 0x44000, 0x54005, 0
    mov esi, 0x43FFB
    mov edi, 0x54000
    mov ecx, 20
    SETF 0x00000002
    TSTART
c03: rep movsb
    TSTOP 3
    CASEEND 3, 0, 0x4400F, 0x54014, 0, 1
    CMPCOPY 0x43FFB, 0x54000, 5, 3

; ---- 04: STD, REP MOVSW, 10 words down from 46006h / 56100h, S page 45h absent: element 4
;          (45FFEh) ----
    ABSENT 0x45
    EXPF 4, 14, 0x45FFE, 0, c04, 6, 0x45FFE, 0x560F8, 0x0400
    mov esi, 0x46006
    mov edi, 0x56100
    mov ecx, 10
    SETF 0x00000002
    std
    TSTART
c04: rep movsw
    TSTOP 4
    CASEEND 4, 0, 0x45FF2, 0x560EC, 0x0400, 1
    cld
    CMPCOPY 0x45FF4, 0x560EE, 5, 4

; ---- 05: MOVSW 47000h -> 57000h, S page 47h absent ----
    ABSENT 0x47
    EXPF 5, 14, 0x47000, 0, c05, 0x0BADF00D, 0x47000, 0x57000, 0
    mov esi, 0x47000
    mov edi, 0x57000
    mov ecx, 0x0BADF00D
    SETF 0x00000002
c05: movsw
    CASEEND 5, 0x0BADF00D, 0x47002, 0x57002, 0, 1
    mov ax, [ss:0x47000]
    cmp ax, [ss:0x57000]
    je c05_ok
    or dword [ss:V_FAIL], (1 << 5)
c05_ok:

; ---- 06: MOVSD 47100h -> 58000h, D page 58h absent (write) ----
    ABSENT 0x58
    EXPF 6, 14, 0x58000, 2, c06, 0x0BADF00D, 0x47100, 0x58000, 0
    mov esi, 0x47100
    mov edi, 0x58000
    mov ecx, 0x0BADF00D
    SETF 0x00000002
c06: movsd
    CASEEND 6, 0x0BADF00D, 0x47104, 0x58004, 0, 1
    CMPCOPY 0x47100, 0x58000, 1, 6

; ---- 07: REPE CMPSW, 16 equal words 48000h / 59FF4h, D page 5Ah absent: element 6's first
;          read (ES:EDI) ----
    COPY 0x48000, 0x59FF4, 8
    ABSENT 0x5A
    EXPF 7, 14, 0x5A000, 0, c07, 10, 0x4800C, 0x5A000, 0x0044
    mov esi, 0x48000
    mov edi, 0x59FF4
    mov ecx, 16
    SETF 0x00000002
    TSTART
c07: repe cmpsw
    TSTOP 7
    CASEEND 7, 0, 0x48020, 0x5A014, 0x0044, 1

; ---- 08: REPE CMPSD, 8 equal dwords 49FF4h / 5C000h, S page 4Ah absent: element 3's second
;          read (DS:ESI) ----
    COPY 0x49FF4, 0x5C000, 8
    ABSENT 0x4A
    EXPF 8, 14, 0x4A000, 0, c08, 5, 0x4A000, 0x5C00C, 0x0044
    mov esi, 0x49FF4
    mov edi, 0x5C000
    mov ecx, 8
    SETF 0x00000002
    TSTART
c08: repe cmpsd
    TSTOP 8
    CASEEND 8, 0, 0x4A014, 0x5C020, 0x0044, 1

; ---- 09: REPE CMPSB, 4 equal bytes 4BFFEh / 5DFFEh, pages 4Ch and 5Eh absent: element 2
;          faults twice (one page each time; the first CR2 is not judged) ----
    COPY 0x4BFFE, 0x5DFFE, 1
    ABSENT 0x4C
    ABSENT 0x5E
    EXPF 9, 14, -1, 0, c09, 2, 0x4C000, 0x5E000, 0x0044
    mov esi, 0x4BFFE
    mov edi, 0x5DFFE
    mov ecx, 4
    SETF 0x00000002
c09: repe cmpsb
    CASEEND 9, 0, 0x4C002, 0x5E002, 0x0044, 2

; ---- 10: CMPSD 4D000h / 5F000h, D page 5Fh absent ----
    COPY 0x4D000, 0x5F000, 1
    COPY 0x4E000, 0x5F100, 1
    ABSENT 0x5F
    EXPF 10, 14, 0x5F000, 0, c10, 0x0BADF00D, 0x4D000, 0x5F000, 0
    mov esi, 0x4D000
    mov edi, 0x5F000
    mov ecx, 0x0BADF00D
    SETF 0x00000002
c10: cmpsd
    CASEEND 10, 0x0BADF00D, 0x4D004, 0x5F004, 0x0044, 1

; ---- 11: CMPSW 4E000h / 5F100h, S page 4Eh absent (the second read) ----
    ABSENT 0x4E
    EXPF 11, 14, 0x4E000, 0, c11, 0x0BADF00D, 0x4E000, 0x5F100, 0
    mov esi, 0x4E000
    mov edi, 0x5F100
    mov ecx, 0x0BADF00D
    SETF 0x00000002
c11: cmpsw
    CASEEND 11, 0x0BADF00D, 0x4E002, 0x5F102, 0x0044, 1

; ---- 12: REP MOVSD, 1024 dwords 4F000h -> 62000h, both pages dropped from the TLB ----
    invlpg [ss:0x4F000]
    invlpg [ss:0x62000]
    NOFAULT 12
    mov esi, 0x4F000
    mov edi, 0x62000
    mov ecx, 1024
    SETF 0x00000002
    TSTART
    rep movsd
    TSTOP 12
    CASEEND 12, 0, 0x50000, 0x63000, 0, 0
    CMPCOPY 0x4F000, 0x62000, 1024, 12

; ---- 13: VGA source: page 64h -> physical A0000h; REP MOVSD 64 dwords to 65000h, then REPE
;          CMPSD against the copy ----
    SETPTE 0x64, 0x000A0023
    NOFAULT 13
    mov esi, 0x64000
    mov edi, 0x65000
    mov ecx, 64
    SETF 0x00000002
    TSTART
    rep movsd
    TSTOP 13
    CASEEND 13, 0, 0x64100, 0x65100, 0, 0
    CMPCOPY 0x20000, 0x65000, 64, -1    ; the bench's wrap: reported only
    mov esi, 0x64000
    mov edi, 0x65000
    mov ecx, 64
    SETF 0x00000002
    repe cmpsd
    CASEEND 13, 0, 0x64100, 0x65100, 0x0044, 0

; ---- 14: REP MOVSB, 16 bytes 67FF8h -> 69000h, page 67h -> A0000h, page 68h -> A1000h absent:
;          element 8 ----
    SETPTE 0x67, 0x000A0023
    SETPTE 0x68, 0x000A1022
    EXPF 14, 14, 0x68000, 0, c14, 8, 0x68000, 0x69008, 0
    mov esi, 0x67FF8
    mov edi, 0x69000
    mov ecx, 16
    SETF 0x00000002
    TSTART
c14: rep movsb
    TSTOP 14
    CASEEND 14, 0, 0x68008, 0x69010, 0, 1
    CMPCOPY 0x20FF8, 0x69000, 4, -1

; ---- 15: REP MOVSD, 16 dwords 48FF0h -> 6A000h with DS limit 48FFFh: element 4 #GP(0) ----
    mov ax, 0x18
    mov ds, ax
    EXPF 15, 13, -1, 0, c15, 12, 0x49000, 0x6A010, 0
    mov esi, 0x48FF0
    mov edi, 0x6A000
    mov ecx, 16
    SETF 0x00000002
c15: rep movsd
    CASEEND 15, 0, 0x49030, 0x6A040, 0, 1
    CMPCOPY 0x48FF0, 0x6A000, 16, 15

; ---- 16: REP MOVSD, 8 dwords 6B000h -> 48FF8h with ES limit 48FFFh: element 2's write #GP(0) ----
    mov ax, 0x18
    mov es, ax
    EXPF 16, 13, -1, 0, c16, 6, 0x6B008, 0x49000, 0
    mov esi, 0x6B000
    mov edi, 0x48FF8
    mov ecx, 8
    SETF 0x00000002
c16: rep movsd
    CASEEND 16, 0, 0x6B020, 0x49018, 0, 1
    CMPCOPY 0x6B000, 0x48FF8, 8, 16

; ---- 17: REPE CMPSD, 4 equal dwords 48FF8h / 6C000h with DS limit 48FFFh: element 2's DS:ESI
;          read #GP(0) ----
    COPY 0x48FF8, 0x6C000, 4
    mov ax, 0x18
    mov ds, ax
    EXPF 17, 13, -1, 0, c17, 2, 0x49000, 0x6C008, 0x0044
    mov esi, 0x48FF8
    mov edi, 0x6C000
    mov ecx, 4
    SETF 0x00000002
c17: repe cmpsd
    CASEEND 17, 0, 0x49008, 0x6C010, 0x0044, 1

; ---- end ----
    mov dword [ss:V_EXPV], 0
    mov eax, 0x5AFFFFFF
    out DATA_PORT, eax
    mov eax, [ss:V_FAIL]
    out DATA_PORT, eax
    test eax, eax
    jnz failed
    mov al, 0x01
    out STATUS_PORT, al
    hlt
failed:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

runaway:
    mov eax, 0x5AEEEEEE
    out DATA_PORT, eax
    mov eax, [ss:V_CASE]
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

; ---- #PF: [esp] error code, EIP, CS, EFLAGS ----
pf_handler:
    push eax
    push ebx
    push edx
    inc dword [ss:V_NFAULT]
    cmp dword [ss:V_NFAULT], 8
    ja runaway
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
    shr ebx, 12                         ; map the page and drop its TLB entry
    or dword [ss:PT_BASE + ebx * 4], 1
    shl ebx, 12
    invlpg [ss:ebx]
    pop edx
    pop ebx
    pop eax
    add esp, 4
    iretd

; ---- #GP: [esp] error code, EIP, CS, EFLAGS ----
gp_handler:
    push eax
    push ebx
    push edx
    inc dword [ss:V_NFAULT]
    cmp dword [ss:V_NFAULT], 8
    ja runaway
    mov eax, [ss:V_CASE]
    shl eax, 8
    or eax, 0xFA00000D
    out DATA_PORT, eax
    xor ebx, ebx
    mov eax, ebx
    out DATA_PORT, eax
    call send_frame
    lea eax, [esp + 12]
    mov edx, 13
    call judge
    mov ax, 0x10                        ; flat DS and ES, then restart
    mov ds, ax
    mov es, ax
    pop edx
    pop ebx
    pop eax
    add esp, 4
    iretd

; E4 <- the frame's error code, EIP, then ECX, ESI, EDI, the frame's EFLAGS & mask (called with
; the handler's three pushes and this call's return address above the frame). Keeps registers
; but EAX.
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

; The first fault of a case against the expectation. EAX -> the frame (error code first), EBX =
; CR2 (0 for #GP), EDX = vector; ECX, ESI, EDI as at the fault. Keeps every register.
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

; [SS:EDI] <- ECX dwords of a pattern seeded by EAX
fill_dwords:
    mov [ss:edi], eax
    add eax, 0x9E3779B9
    rol eax, 5
    add edi, 4
    dec ecx
    jnz fill_dwords
    ret

; [SS:EDI] <- [SS:ESI], ECX dwords
copy_dwords:
    mov eax, [ss:esi]
    mov [ss:edi], eax
    add esi, 4
    add edi, 4
    dec ecx
    jnz copy_dwords
    ret

; EDX <- the number of differing dwords of [SS:ESI] and [SS:EDI], ECX dwords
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
