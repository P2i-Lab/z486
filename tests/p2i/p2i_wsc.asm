; p2i_wsc.asm (P2i Lab, 2026-12-09): REP MOVS under the Fast core's wsc rule (data_access.sv: in the clock of
; microcode word 202, IND <- ES:TMPC, the sidecar prereads the page of the last microcode write instead of the
; source page a second time, so that the write at 203 posts through the direct store port with paging on).
; The rule changes only which page the sidecar holds. Every part checks what the 486 defines (Intel i486 PRM:
; REP, #PF, #GP): final ECX / ESI / EDI / flags, the copied data and the bytes around it, and for a fault its
; vector, CR2, error code, EIP (the string instruction), ECX / ESI / EDI of the faulting element; the handler
; repairs the cause and the instruction restarts and completes. Protected mode, paging on (cr3 = 0, the page
; table of linear 0-3FFFFFh at 1000h), CPL 0. Destination pages are read and written once before each copy so
; that their translations sit in the TLBs, dirty: the rule then takes the direct port from element 2 on.
;   01 REP MOVSD, 3000 dwords, 40010h -> 48FF4h (the destination crosses 3 pages, the source 2, elsewhere)
;   02 REP MOVSB 5001 bytes, REP MOVSW 2500 words, REP MOVSD with ECX 0, then 1, then 2
;   03 REP MOVSD, 64 dwords to linear 90FC0h: page 90h -> frame 50h, 91h -> frame 52h; element 16 is the
;      first in 91h (sentinels: frame 50h's first dword, frame 51h, frame 52h's last dword)
;   04 the same downwards (DF=1) from 9103Ch: element 16 is the first in 90h
;   05 #PF: destination page 93h absent, element 32 (error 2); the handler maps it
;   06 #PF: destination page 96h read-only with CR0.WP=1, element 24 (error 3); the handler allows writes
;   07 #GP(0): ES limit 48FFFh, element 32; the handler loads a flat ES
;   08 linear pages 97h and 98h on one frame (58h): D = S + 4 (DF=0), D = S - 4 (DF=0), D = S + 4 (DF=1)
;   09 a16 (67h): SI from FF80h and DI from FFE0h wrap through 0 (DS base 40000h, ES base 60000h), CX 64
;   10 SMC: REP MOVSD rewrites a function the core has just run 20 times (page 13h), then calls it
;   11 the destination crosses from RAM (page 9Ah -> frame 59h) into VGA memory (page 9Bh -> A0000h)
;   12 REP MOVSD downwards, 1500 dwords
;   13 INTR (vector 20h) during a 2048-dword REP MOVSD: every frame inside it holds one element boundary,
;      ESI - ESI0 = EDI - EDI0 = 4 (ECX0 - ECX), IF set (where the interrupts land depends on the speed)
;   14 paging off for one REP MOVSD of 1000 dwords (the rule is off there: HEAD's path), then paging on
; Port E4: one word per part, a hash of its results (final registers and flags, the fault frames, the data
; mismatch count; nothing that depends on timing), then the fail mask (bit n: part n wrong). Status port E0:
; 01 when every part is right, FFh otherwise. Port 80h: the cycles of parts 1, 2 and 12 (not compared).
; +p2i_wsc_off must give the same E4 words (HEAD's cycles). +p2i_wsc_break is stopped in part 1 at the first
; destination page crossing (element 3) by data_access.sv's "P2I WSC MISMATCH (b)"; without that check,
; parts 1-6, 9 and 11-13 would fail their own judgments (7, 8, 10 and 14 have no crossing after element 1).
; +mem_wrap_writes (the .json): the bench stores part 11's VGA writes (A0000h-A00FFh) at 20000h-200FFh and
; reads A0000h from there, so the part reads them back through linear 9B000h (20000h is unused otherwise).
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
INTR_VECTOR    equ 0x20
FLAGMASK       equ 0x0CD5
CODE_BASE      equ 0x00010000
PT_BASE        equ 0x00001000          ; page table of linear 0-3FFFFFh (cr3 = 0)
SAVE           equ 0x0005B000          ; part 8: the frame before each copy; part 9: two sentinels
VAR            equ 0x00030000
V_FAIL   equ VAR + 0x00
V_CASE   equ VAR + 0x04
V_NFAULT equ VAR + 0x08
V_EXPV   equ VAR + 0x0C                ; expected vector (0: no fault expected)
V_ECR2   equ VAR + 0x10                ; -1: not judged
V_EERR   equ VAR + 0x14
V_EEIP   equ VAR + 0x18
V_EECX   equ VAR + 0x1C
V_EESI   equ VAR + 0x20
V_EEDI   equ VAR + 0x24
V_EFL    equ VAR + 0x28
V_CHK    equ VAR + 0x2C                ; 1: judge the next fault
V_T0     equ VAR + 0x30
V_HASH   equ VAR + 0x34                ; the running part's word
V_MIS    equ VAR + 0x38                ; the running part's data mismatches
V_ARMS   equ VAR + 0x3C                ; part 13: further INTR requests the handler may make
V_MID    equ VAR + 0x40                ;   interrupts taken inside the REP
V_VIOL   equ VAR + 0x44                ;   frames found wrong
V_N0     equ VAR + 0x48
V_S0     equ VAR + 0x4C
V_D0     equ VAR + 0x50

align 8
gdt:
    dq 0
    dq 0x00cf9b010000ffff               ; 08: code, base 10000h, 4 GB, 32-bit
    dq 0x00cf93000000ffff               ; 10: data, base 0, 4 GB
    dq 0x0044930000008fff               ; 18: data, base 0, limit 48FFFh (bytes)
    dq 0x004093060000ffff               ; 20: data, base 60000h, limit FFFFh
    dq 0x004093040000ffff               ; 28: data, base 40000h, limit FFFFh
gdt_end:
gdt_desc:
    dw gdt_end - gdt - 1
    dd CODE_BASE + gdt

align 8
idt:
    times 13 dq 0
    dw gp_handler, 0x0008, 0x8E00, 0    ; 0D: #GP
    dw pf_handler, 0x0008, 0x8E00, 0    ; 0E: #PF
    times (INTR_VECTOR - 15) dq 0
    dw irq_handler, 0x0008, 0x8E00, 0   ; 20: the bench's INTR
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

%macro BEGIN 1                          ; a part with no fault expected
    mov dword [ss:V_CASE], %1
    mov dword [ss:V_HASH], %1
    mov dword [ss:V_MIS], 0
    mov dword [ss:V_EXPV], 0
    mov dword [ss:V_CHK], 1
    mov dword [ss:V_NFAULT], 0
%endmacro

%macro EXPF 9                           ; part, vector, CR2 (-1: not judged), error, EIP, ECX, ESI, EDI, flags
    mov dword [ss:V_CASE], %1
    mov dword [ss:V_HASH], %1
    mov dword [ss:V_MIS], 0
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

%macro REGS 5                           ; ECX, ESI, EDI, flags & mask, faults: mixed into the word, judged
    pushfd
    pop edx
    and edx, FLAGMASK
    mov eax, ecx
    call mix
    mov eax, esi
    call mix
    mov eax, edi
    call mix
    mov eax, edx
    call mix
    mov eax, [ss:V_NFAULT]
    call mix
    cmp ecx, %1
    jne %%bad
    cmp esi, %2
    jne %%bad
    cmp edi, %3
    jne %%bad
    cmp edx, %4
    jne %%bad
    cmp dword [ss:V_NFAULT], %5
    je %%ok
%%bad:
    call failcase
%%ok:
%endmacro

%macro CMPCOPY 3                        ; S, D, dwords: the differing dwords added to the mismatches
    mov esi, %1
    mov edi, %2
    mov ecx, %3
    call cmp_dwords
    add [ss:V_MIS], edx
%endmacro

%macro SENT 2                           ; the dword at %1 must still be %2
    cmp dword [ss:%1], %2
    je %%ok
    inc dword [ss:V_MIS]
%%ok:
%endmacro

%macro SENTB 2
    cmp byte [ss:%1], %2
    je %%ok
    inc dword [ss:V_MIS]
%%ok:
%endmacro

%macro SENTW 2
    cmp word [ss:%1], %2
    je %%ok
    inc dword [ss:V_MIS]
%%ok:
%endmacro

%macro CHKEAX 1                         ; EAX (mixed into the word) must be %1
    call mix
    cmp eax, %1
    je %%ok
    inc dword [ss:V_MIS]
%%ok:
%endmacro

%macro PARTEND 0                        ; the mismatches judged and mixed, then the part's word to E4
    mov eax, [ss:V_MIS]
    call mix
    cmp dword [ss:V_MIS], 0
    je %%ok
    call failcase
%%ok:
    mov eax, [ss:V_HASH]
    out DATA_PORT, eax
%endmacro

%macro FILL 3                           ; start, dwords, seed
    mov edi, %1
    mov ecx, %2
    mov eax, %3
    call fill_dwords
%endmacro

%macro WARM 2                           ; read %2 dwords from %1: the source lines into the L1
    mov esi, %1
    mov ecx, %2
    call warm_dwords
%endmacro

%macro SAVEF 1                          ; SAVE <- the first 256 dwords of frame %1
    mov esi, %1
    mov edi, SAVE
    mov ecx, 256
    call copy_dwords
%endmacro

%macro SETPTE 2                         ; page %1's entry <- %2
    mov dword [ss:PT_BASE + (%1) * 4], %2
    invlpg [ss:(%1) << 12]
%endmacro

%macro TOUCH 1                          ; read and write back a dword of linear %1 (translation in the TLBs)
    mov eax, [ss:%1]
    mov [ss:%1], eax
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
    mov dword [ss:V_CHK], 0
    mov dword [ss:V_NFAULT], 0
    mov dword [ss:V_ARMS], 0
    mov al, INTR_VECTOR                 ; the bench's INTR: vector 20h, delay counted in cycles
    out SIG_VEC_PORT, al
    xor eax, eax
    out SIG_INSTR_PORT, ax
    FILL 0x40000, 8192, 0x31415926      ; sources: pages 40h-47h, never written

; ---- 01: REP MOVSD, 3000 dwords, 40010h -> 48FF4h ----
    FILL 0x48000, 4096, 0x0BADBEEF      ; pages 48h-4Bh
    mov dword [ss:0x48FF0], 0x5E000101
    mov dword [ss:0x4BED4], 0x5E000102
    TOUCH 0x48000
    TOUCH 0x49000
    TOUCH 0x4A000
    TOUCH 0x4B000
    BEGIN 1
    mov esi, 0x40010
    mov edi, 0x48FF4
    mov ecx, 3000
    SETF 0x00000002
    TSTART
    rep movsd
    TSTOP 1
    REGS 0, 0x42EF0, 0x4BED4, 0, 0
    CMPCOPY 0x40010, 0x48FF4, 3000
    SENT 0x48FF0, 0x5E000101
    SENT 0x4BED4, 0x5E000102
    PARTEND

; ---- 02: REP MOVSB 5001 bytes 43003h -> 4C001h; REP MOVSW 2500 words 44402h -> 4E002h;
;          REP MOVSD with ECX 0, 1, 2 from 45000h to 4F800h ----
    FILL 0x4C000, 4096, 0x0DEFACED      ; pages 4Ch-4Fh
    mov byte [ss:0x4C000], 0xA5
    mov byte [ss:0x4D38A], 0x5A
    mov word [ss:0x4E000], 0xA55A
    mov word [ss:0x4F38A], 0x5AA5
    mov dword [ss:0x4F800], 0x0E0E0E00
    mov dword [ss:0x4F80C], 0x0E0E0E03
    TOUCH 0x4C000
    TOUCH 0x4D000
    TOUCH 0x4E000
    TOUCH 0x4F000
    BEGIN 2
    mov esi, 0x43003
    mov edi, 0x4C001
    mov ecx, 5001
    SETF 0x00000002
    TSTART
    rep movsb
    TSTOP 2
    REGS 0, 0x4438C, 0x4D38A, 0, 0
    mov esi, 0x43003
    mov edi, 0x4C001
    mov ecx, 5001
    call cmp_bytes
    add [ss:V_MIS], edx
    SENTB 0x4C000, 0xA5
    SENTB 0x4D38A, 0x5A
    mov esi, 0x44402
    mov edi, 0x4E002
    mov ecx, 2500
    SETF 0x00000002
    TSTART
    rep movsw
    TSTOP 3
    REGS 0, 0x4578A, 0x4F38A, 0, 0
    mov esi, 0x44402
    mov edi, 0x4E002
    mov ecx, 5000
    call cmp_bytes
    add [ss:V_MIS], edx
    SENTW 0x4E000, 0xA55A
    SENTW 0x4F38A, 0x5AA5
    mov esi, 0x45000
    mov edi, 0x4F800
    xor ecx, ecx
    SETF 0x00000002
    rep movsd
    REGS 0, 0x45000, 0x4F800, 0, 0
    SENT 0x4F800, 0x0E0E0E00
    mov ecx, 1
    SETF 0x00000002
    rep movsd
    REGS 0, 0x45004, 0x4F804, 0, 0
    mov ecx, 2
    SETF 0x00000002
    rep movsd
    REGS 0, 0x4500C, 0x4F80C, 0, 0
    CMPCOPY 0x45000, 0x4F800, 3
    SENT 0x4F80C, 0x0E0E0E03
    PARTEND

; ---- 03: the destination crosses into another frame: linear 90h -> frame 50h, 91h -> frame 52h ----
    SETPTE 0x90, 0x00050063
    SETPTE 0x91, 0x00052063
    FILL 0x50000, 3072, 0x2468ACE0      ; frames 50h-52h, through their identity addresses
    mov dword [ss:0x50000], 0x5E000301
    mov dword [ss:0x51000], 0x5E000302
    mov dword [ss:0x52FFC], 0x5E000303
    TOUCH 0x90F00
    TOUCH 0x91F00
    WARM 0x46000, 64
    BEGIN 3
    mov esi, 0x46000
    mov edi, 0x90FC0
    mov ecx, 64
    SETF 0x00000002
    rep movsd
    REGS 0, 0x46100, 0x910C0, 0, 0
    CMPCOPY 0x46000, 0x90FC0, 64
    SENT 0x50000, 0x5E000301
    SENT 0x51000, 0x5E000302
    SENT 0x52FFC, 0x5E000303
    PARTEND

; ---- 04: the same downwards (DF=1): from 9103Ch, element 16 the first in page 90h ----
    FILL 0x50000, 3072, 0x13579BDF
    mov dword [ss:0x50000], 0x5E000401
    mov dword [ss:0x51000], 0x5E000402
    mov dword [ss:0x52FFC], 0x5E000403
    TOUCH 0x90F00
    TOUCH 0x91F00
    WARM 0x46000, 64
    BEGIN 4
    mov esi, 0x460FC
    mov edi, 0x9103C
    mov ecx, 64
    SETF 0x00000402
    rep movsd
    REGS 0, 0x45FFC, 0x90F3C, 0x0400, 0
    cld
    CMPCOPY 0x46000, 0x90F40, 64
    SENT 0x50000, 0x5E000401
    SENT 0x51000, 0x5E000402
    SENT 0x52FFC, 0x5E000403
    PARTEND

; ---- 05: #PF, destination page 93h absent: element 32, error 2 (write, not present) ----
    SETPTE 0x92, 0x00053063
    SETPTE 0x93, 0x00054062             ; not present
    FILL 0x53000, 2048, 0x0F0F1E1E      ; frames 53h-54h
    TOUCH 0x92F00
    WARM 0x46800, 64
    EXPF 5, 14, 0x93000, 2, c05, 32, 0x46880, 0x93000, 0
    mov esi, 0x46800
    mov edi, 0x92F80
    mov ecx, 64
    SETF 0x00000002
c05: rep movsd
    REGS 0, 0x46900, 0x93080, 0, 1
    CMPCOPY 0x46800, 0x92F80, 64
    PARTEND

; ---- 06: #PF, destination page 96h read-only with CR0.WP=1: element 24, error 3 ----
    SETPTE 0x95, 0x00056063
    SETPTE 0x96, 0x00057061             ; present, read-only
    FILL 0x56000, 2048, 0x3C3C4B4B      ; frames 56h-57h
    mov eax, cr0
    or eax, 0x00010000                  ; WP
    mov cr0, eax
    TOUCH 0x95F00
    mov eax, [ss:0x96F00]               ; read only: its translation in the TLBs
    WARM 0x47000, 48
    EXPF 6, 14, 0x96000, 3, c06, 24, 0x47060, 0x96000, 0
    mov esi, 0x47000
    mov edi, 0x95FA0
    mov ecx, 48
    SETF 0x00000002
c06: rep movsd
    REGS 0, 0x470C0, 0x96060, 0, 1
    mov eax, cr0
    and eax, 0xFFFEFFFF
    mov cr0, eax
    CMPCOPY 0x47000, 0x95FA0, 48
    PARTEND

; ---- 07: #GP(0), ES limit 48FFFh: element 32 ----
    FILL 0x48000, 2048, 0x55AA33CC      ; pages 48h-49h
    TOUCH 0x48000
    TOUCH 0x49000
    WARM 0x47400, 64
    mov ax, 0x18
    mov es, ax
    EXPF 7, 13, -1, 0, c07, 32, 0x47480, 0x49000, 0
    mov esi, 0x47400
    mov edi, 0x48F80
    mov ecx, 64
    SETF 0x00000002
c07: rep movsd
    REGS 0, 0x47500, 0x49080, 0, 1
    CMPCOPY 0x47400, 0x48F80, 64
    PARTEND

; ---- 08: linear pages 97h and 98h on one frame (58h) ----
    SETPTE 0x97, 0x00058063
    SETPTE 0x98, 0x00058063
    TOUCH 0x97F00
    TOUCH 0x98F00
    BEGIN 8
    ; (a) D = S + 4, DF=0, 200 dwords: dwords 1-200 of the frame become its dword 0
    FILL 0x58000, 1024, 0x600DF00D
    SAVEF 0x58000
    WARM 0x97000, 256
    mov esi, 0x97000
    mov edi, 0x98004
    mov ecx, 200
    SETF 0x00000002
    rep movsd
    REGS 0, 0x97320, 0x98324, 0, 0
    mov eax, [ss:SAVE]
    mov esi, 0x58004
    mov ecx, 200
    call cmp_fill
    add [ss:V_MIS], edx
    CMPCOPY SAVE, 0x58000, 1
    CMPCOPY SAVE + 0x324, 0x58324, 1
    ; (b) D = S - 4, DF=0, 200 dwords: dword k of the frame becomes its dword k + 1
    FILL 0x58000, 1024, 0x0BEEF00D
    SAVEF 0x58000
    WARM 0x97000, 256
    mov esi, 0x97004
    mov edi, 0x98000
    mov ecx, 200
    SETF 0x00000002
    rep movsd
    REGS 0, 0x97324, 0x98320, 0, 0
    CMPCOPY SAVE + 4, 0x58000, 200
    CMPCOPY SAVE + 0x320, 0x58320, 2
    ; (c) D = S + 4, DF=1, 64 dwords from the top: dword k + 1 of the frame becomes its dword k
    FILL 0x58000, 1024, 0x0FACADE0
    SAVEF 0x58000
    WARM 0x97000, 256
    mov esi, 0x970FC
    mov edi, 0x98100
    mov ecx, 64
    SETF 0x00000402
    rep movsd
    REGS 0, 0x96FFC, 0x98000, 0x0400, 0
    cld
    CMPCOPY SAVE, 0x58004, 64
    CMPCOPY SAVE, 0x58000, 1
    CMPCOPY SAVE + 0x104, 0x58104, 1
    PARTEND

; ---- 09: a16 (67h): SI from FF80h, DI from FFE0h, CX 64 (DS base 40000h, ES base 60000h) ----
    FILL 0x60000, 64, 0x0A160A16        ; ES:0000-00FF
    FILL 0x6FF00, 64, 0x0A16F000        ; ES:FF00-FFFF
    mov eax, [ss:0x600E0]               ; the dwords just after and just before the destination
    mov [ss:SAVE], eax
    mov eax, [ss:0x6FFDC]
    mov [ss:SAVE + 4], eax
    TOUCH 0x60000
    TOUCH 0x6F000
    WARM 0x4FF80, 32
    WARM 0x40000, 32
    BEGIN 9
    mov ax, 0x28
    mov ds, ax
    mov ax, 0x20
    mov es, ax
    mov esi, 0x1234FF80
    mov edi, 0x5678FFE0
    mov ecx, 0xABCD0040
    SETF 0x00000002
    db 0x67, 0xF3, 0xA5                 ; a16 rep movsd
    REGS 0xABCD0000, 0x12340080, 0x567800E0, 0, 0
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    call cmp_a16
    add [ss:V_MIS], edx
    CMPCOPY SAVE, 0x600E0, 1
    CMPCOPY SAVE + 4, 0x6FFDC, 1
    PARTEND

; ---- 10: SMC: REP MOVSD rewrites smc_fn (page 13h) right after the core ran it ----
    BEGIN 10
    TOUCH CODE_BASE + smc_pad           ; page 13h written once: its translation dirty
    mov ebx, 20
p10_hot:
    call smc_fn
    dec ebx
    jnz p10_hot
    CHKEAX 0x11111111
    mov esi, CODE_BASE + body2
    mov edi, CODE_BASE + smc_fn
    mov ecx, 16
    SETF 0x00000002
    rep movsd
    REGS 0, CODE_BASE + body2 + 64, CODE_BASE + smc_fn + 64, 0, 0
    call smc_fn
    CHKEAX 0x22222222
    mov esi, CODE_BASE + body1
    mov edi, CODE_BASE + smc_fn
    mov ecx, 16
    SETF 0x00000002
    rep movsd
    REGS 0, CODE_BASE + body1 + 64, CODE_BASE + smc_fn + 64, 0, 0
    call smc_fn
    CHKEAX 0x11111111
    PARTEND

; ---- 11: the destination crosses from RAM (page 9Ah -> frame 59h) into VGA memory (9Bh -> A0000h) ----
    SETPTE 0x9A, 0x00059063
    SETPTE 0x9B, 0x000A0063
    FILL 0x59000, 1024, 0x7E577E57
    mov dword [ss:0x59000], 0x5E000B01
    mov edi, 0x9B000                    ; VGA dwords 0-63 cleared with plain stores
    mov ecx, 64
    xor eax, eax
p11_clr:
    mov [ss:edi], eax
    add edi, 4
    dec ecx
    jnz p11_clr
    TOUCH 0x9AF00
    TOUCH 0x9B100
    WARM 0x47800, 64
    BEGIN 11
    mov esi, 0x47800
    mov edi, 0x9AF80
    mov ecx, 64
    SETF 0x00000002
    rep movsd
    REGS 0, 0x47900, 0x9B080, 0, 0
    CMPCOPY 0x47800, 0x9AF80, 64        ; 9B000h-9B07Fh read back from VGA memory
    SENT 0x59000, 0x5E000B01
    PARTEND

; ---- 12: REP MOVSD downwards, 1500 dwords: S from 45FFCh, D from 657F0h ----
    FILL 0x64000, 2048, 0x12121212      ; pages 64h-65h
    mov dword [ss:0x64080], 0x5E000C01
    mov dword [ss:0x657F4], 0x5E000C02
    TOUCH 0x64000
    TOUCH 0x65000
    BEGIN 12
    mov esi, 0x45FFC
    mov edi, 0x657F0
    mov ecx, 1500
    SETF 0x00000402
    TSTART
    rep movsd
    TSTOP 12
    REGS 0, 0x4488C, 0x64080, 0x0400, 0
    cld
    CMPCOPY 0x44890, 0x64084, 1500
    SENT 0x64080, 0x5E000C01
    SENT 0x657F4, 0x5E000C02
    PARTEND

; ---- 13: INTR during a 2048-dword REP MOVSD, 40000h -> 5D000h ----
    FILL 0x5D000, 2048, 0x0C0FFEE0      ; pages 5Dh-5Eh
    TOUCH 0x5D000
    TOUCH 0x5E000
    BEGIN 13
    mov dword [ss:V_MID], 0
    mov dword [ss:V_VIOL], 0
    mov dword [ss:V_N0], 2048
    mov dword [ss:V_S0], 0x40000
    mov dword [ss:V_D0], 0x5D000
    mov dword [ss:V_ARMS], 5
    mov ax, 300
    out SIG_CYC_PORT, ax
    mov esi, 0x40000
    mov edi, 0x5D000
    mov ecx, 2048
    SETF 0x00000202                     ; IF=1
    mov al, 1
    out SIGNAL_PORT, al
c13: rep movsd
    mov dword [ss:V_ARMS], 0            ; no more requests; a pending one lands here
    nop
    nop
    nop
    cli
    REGS 0, 0x42000, 0x5F000, 0, 0
    CMPCOPY 0x40000, 0x5D000, 2048
    mov eax, [ss:V_VIOL]
    add [ss:V_MIS], eax
    cmp dword [ss:V_MID], 0
    jne p13_mid
    inc dword [ss:V_MIS]                ; no interrupt came inside the REP
p13_mid:
    PARTEND

; ---- 14: paging off (linear = physical below 80000h), REP MOVSD 1000 dwords 41000h -> 66000h ----
    FILL 0x66000, 1024, 0x0E0E0E0E      ; page 66h
    mov dword [ss:0x65FFC], 0x5E000E00
    mov dword [ss:0x66FA0], 0x5E000E01
    BEGIN 14
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    jmp short p14_off
p14_off:
    mov esi, 0x41000
    mov edi, 0x66000
    mov ecx, 1000
    SETF 0x00000002
    rep movsd
    REGS 0, 0x41FA0, 0x66FA0, 0, 0
    mov eax, cr0
    or eax, 0x80000000
    mov cr0, eax
    jmp short p14_on
p14_on:
    CMPCOPY 0x41000, 0x66000, 1000
    SENT 0x65FFC, 0x5E000E00
    SENT 0x66FA0, 0x5E000E01
    PARTEND

; ---- end: the fail mask ----
    mov dword [ss:V_EXPV], 0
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

; ---- #PF: [esp] error code, EIP, CS, EFLAGS. Not present: map the page; protection: allow writes ----
pf_handler:
    push eax
    push ebx
    push edx
    inc dword [ss:V_NFAULT]
    cmp dword [ss:V_NFAULT], 8
    ja runaway
    mov ebx, cr2
    mov eax, 14
    call mix
    mov eax, ebx
    call mix
    lea eax, [esp + 12]
    call mixframe
    mov edx, 14
    call judge
    mov eax, ebx
    shr eax, 12
    test dword [ss:esp + 12], 1
    jnz .wp
    or dword [ss:PT_BASE + eax * 4], 1
    jmp .inv
.wp:
    or dword [ss:PT_BASE + eax * 4], 2
.inv:
    invlpg [ss:ebx]
    pop edx
    pop ebx
    pop eax
    add esp, 4
    iretd

; ---- #GP: [esp] error code, EIP, CS, EFLAGS. Flat DS and ES, then restart ----
gp_handler:
    push eax
    push ebx
    push edx
    inc dword [ss:V_NFAULT]
    cmp dword [ss:V_NFAULT], 8
    ja runaway
    xor ebx, ebx
    mov eax, 13
    call mix
    lea eax, [esp + 12]
    call mixframe
    mov edx, 13
    call judge
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    pop edx
    pop ebx
    pop eax
    add esp, 4
    iretd

; ---- INTR (vector 20h): [esp] EIP, CS, EFLAGS. A frame at c13 must hold one element boundary ----
irq_handler:
    push eax
    push edx
    cmp dword [ss:esp + 8], c13
    jne .rearm
    inc dword [ss:V_MID]
    test dword [ss:esp + 16], 0x200
    jz .viol
    mov eax, [ss:V_N0]
    sub eax, ecx
    shl eax, 2
    mov edx, esi
    sub edx, [ss:V_S0]
    cmp eax, edx
    jne .viol
    mov edx, edi
    sub edx, [ss:V_D0]
    cmp eax, edx
    je .rearm
.viol:
    inc dword [ss:V_VIOL]
.rearm:
    cmp dword [ss:V_ARMS], 0
    je .done
    dec dword [ss:V_ARMS]
    mov al, 1
    out SIGNAL_PORT, al
.done:
    pop edx
    pop eax
    iretd

; the part's word <- rol(word, 7) xor EAX (keeps every register)
mix:
    rol dword [ss:V_HASH], 7
    xor [ss:V_HASH], eax
    ret

; the fault frame at [EAX] (error code, EIP, CS, EFLAGS) and ECX, ESI, EDI into the part's word; keeps EAX
mixframe:
    push ebx
    mov ebx, eax
    mov eax, [ss:ebx]
    call mix
    mov eax, [ss:ebx + 4]
    call mix
    mov eax, [ss:ebx + 12]
    and eax, FLAGMASK
    call mix
    mov eax, ecx
    call mix
    mov eax, esi
    call mix
    mov eax, edi
    call mix
    mov eax, ebx
    pop ebx
    ret

; V_FAIL |= 1 << part (keeps every register)
failcase:
    push eax
    push ecx
    mov ecx, [ss:V_CASE]
    mov eax, 1
    shl eax, cl
    or [ss:V_FAIL], eax
    pop ecx
    pop eax
    ret

; The first fault of a part against the expectation. EAX -> the frame (error code first), EBX = CR2 (0 for
; #GP), EDX = vector; ECX, ESI, EDI as at the fault. Keeps every register.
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
    call failcase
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

; read ECX dwords from [SS:ESI]
warm_dwords:
    mov eax, [ss:esi]
    add esi, 4
    dec ecx
    jnz warm_dwords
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

; EDX <- the number of differing bytes of [SS:ESI] and [SS:EDI], ECX bytes
cmp_bytes:
    xor edx, edx
.loop:
    mov al, [ss:esi]
    cmp al, [ss:edi]
    je .same
    inc edx
.same:
    inc esi
    inc edi
    dec ecx
    jnz .loop
    ret

; EDX <- the number of the ECX dwords at [SS:ESI] that differ from EAX
cmp_fill:
    xor edx, edx
.loop:
    cmp eax, [ss:esi]
    je .same
    inc edx
.same:
    add esi, 4
    dec ecx
    jnz .loop
    ret

; EDX <- part 9's mismatches: dword k at 60000h + ((FFE0h + 4k) mod 64K) against 40000h + ((FF80h + 4k)
; mod 64K), k = 0..63
cmp_a16:
    xor edx, edx
    xor ecx, ecx
.loop:
    mov esi, 0xFF80
    add esi, ecx
    and esi, 0xFFFF
    mov edi, 0xFFE0
    add edi, ecx
    and edi, 0xFFFF
    mov eax, [ss:0x40000 + esi]
    cmp eax, [ss:0x60000 + edi]
    je .same
    inc edx
.same:
    add ecx, 4
    cmp ecx, 256
    jb .loop
    ret

align 4
body1:                                  ; smc_fn's first body (64 bytes)
    mov eax, 0x11111111
    ret
    times 64 - ($ - body1) db 0x90
body2:                                  ; its second body
    mov eax, 0x22222222
    ret
    times 64 - ($ - body2) db 0x90

times 0x3000 - ($ - $$) db 0x90
smc_fn:                                 ; linear 13000h: page 13h holds only this and smc_pad
    mov eax, 0x11111111
    ret
    times 64 - ($ - smc_fn) db 0x90
times 0x3F00 - ($ - $$) db 0
smc_pad:
    dd 0
times 0x4000 - ($ - $$) db 0
