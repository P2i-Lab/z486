; p2i_strrd_real.asm - P2i Lab: MOVS and CMPS in real mode (lot r1, change "strrd",
; edit_r1_strrd.py, timing study 6 str-p1)
;
; The string reads of MOVS and CMPS (microcode 1FD, 201, 212, 220, 222, 22C, 22E) now let their
; next word (IND, SIGMA or TMPC only) run in the read's resolve cycle also when the sidecar TLB
; did not hold the read's page, which is the case on every element when the source and the
; destination are in different 4K pages. This program runs every real-mode form with the two
; strings in different pages (the changed path) and in one page (unchanged), and sends what it
; sees to port E4, so that base7, the changed core and the changed core with +p2i_strrd_off can
; be compared word for word. Nothing sent depends on timing.
;   per case nn: 5A0000nn, ECX, ESI, EDI, EFLAGS & 0CD5h (OF DF SF ZF AF PF CF), then the case's
;   extra words (a copy's mismatch count, a checksum, a flag accumulator, loaded bytes).
;   last: 5AFFFFFF and the fail mask (bit nn: case nn's judged values were wrong).
; Judged here (Intel i486 Programmer's Reference Manual, MOVS / CMPS / REP / XLAT): the final
; ECX, ESI and EDI, the flags where the data fix them, and every copy (mismatch count 0). The
; VGA case reads A000:xxxx, where the bench's 512 KB memory wraps (physical A0100h reads 20100h):
; its copy is checked against what it read back, not against the source area.
; Cycle counts of each case go to port 80h (not compared): the changed core is faster on every
; case marked "pages differ" (about one cycle per element: REP MOVS 5 -> 4, REP CMPS 10 -> 9).
;   01  REP MOVSB, pages differ              10  REPNE CMPSW (stops on the one equal word)
;   02  REP MOVSW, pages differ              11  REPE CMPSW with CX = 0 (no element)
;   03  REP MOVSD, pages differ              12  CMPSB / CMPSW / CMPSD chain (flag accumulator)
;   04  A32 REP MOVSD, pages differ          13  STD, REPE CMPSB backwards with a mismatch
;   05  REP MOVSD in one page (unchanged)    14  A32 REPE CMPSD (all equal)
;   06  STD, REP MOVSW backwards             15  VGA source: REP MOVSD, REPE CMPSD, MOVSB
;   07  MOVSB / MOVSW / MOVSD chain, FS and  16  XLAT whose table page is not the sidecar's
;       ES source overrides, A32 MOVSD          (unchanged; BAD=1 and BAD=2 fire here)
;   08  REPE CMPSB with a mismatch           17  LODS / SCAS (unchanged)
;   09  REPE CMPSD, all equal
; Status port E0: 01 when the fail mask is 0, FFh otherwise.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
TIME_PORT   equ 0x80                ; cycle counts (not compared)
CYCLE_PORT  equ 0xFC                ; the bench's cycle counter
FLAGMASK    equ 0x0CD5

SEG_A     equ 0x2000                ; sources, 20000h-2FFFFh (written by the fill only)
SEG_B     equ 0x3000                ; destinations, 30000h-3FFFFh
SEG_C     equ 0x4000                ; third area, 40000h-4FFFFh
SEG_VGA   equ 0xA000                ; the VGA window (device page, never cached)
SEG_STACK equ 0x7000
V_FAIL    equ 0x0000                ; SS:0000 fail mask
V_T0      equ 0x0004                ; SS:0004 cycle count at the case start

%macro SETF 1                       ; EFLAGS <- %1 (IF = 0)
    push dword %1
    popfd
%endmacro

%macro TSTART 0
    push eax
    in eax, CYCLE_PORT
    mov [ss:V_T0], eax
    pop eax
%endmacro

%macro TSTOP 1                      ; cycles of case %1 -> port 80h: 7A0000nn, count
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

%macro REPORT 1                     ; E4: 5A0000nn, ECX, ESI, EDI, flags; EDX = flags & mask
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
%endmacro

%macro EXPECT 5                     ; ECX, ESI, EDI, flags (-1: not judged), case
    cmp ecx, %1
    jne %%bad
    cmp esi, %2
    jne %%bad
    cmp edi, %3
    jne %%bad
%if (%4) >= 0
    cmp edx, %4
    jne %%bad
%endif
    jmp %%ok
%%bad:
    or dword [ss:V_FAIL], (1 << (%5))
%%ok:
%endmacro

%macro OUTEDX 0
    mov eax, edx
    out DATA_PORT, eax
%endmacro

%macro ZERO_EDX 1                   ; EDX must be 0 (a mismatch count) for case %1
    test edx, edx
    jz %%ok
    or dword [ss:V_FAIL], (1 << (%1))
%%ok:
%endmacro

%macro CMPCOPY 6                    ; seg1, off1, seg2, off2, dwords, case: E4 mismatches, judged
    mov ax, %1
    mov fs, ax
    mov ax, %3
    mov gs, ax
    mov si, %2
    mov di, %4
    mov cx, %5
    call cmp_dwords
    OUTEDX
    ZERO_EDX %6
%endmacro

%macro CSUM 3                       ; seg, off, dwords: E4 checksum (compared only)
    mov ax, %1
    mov gs, ax
    mov di, %2
    mov cx, %3
    call csum_dwords
    OUTEDX
%endmacro

%macro COPY 5                       ; seg1, off1 -> seg2, off2, dwords (plain loads and stores)
    mov ax, %1
    mov fs, ax
    mov ax, %3
    mov gs, ax
    mov si, %2
    mov di, %4
    mov cx, %5
    call copy_dwords
%endmacro

start:
    cli
    cld
    mov ax, SEG_STACK
    mov ss, ax
    mov sp, 0xFFF0
    mov dword [ss:V_FAIL], 0

    ; sources: SEG_A 0000-7FFF and SEG_C 0000-0FFF, a pseudo-random pattern
    mov ax, SEG_A
    mov ds, ax
    xor bx, bx
    mov cx, 8192
    mov eax, 0x13579BDF
    call fill_dwords
    mov ax, SEG_C
    mov ds, ax
    xor bx, bx
    mov cx, 1024
    mov eax, 0x2468ACE1
    call fill_dwords

; ---- 01: REP MOVSB, 1000 bytes, 20101h -> 30203h (pages 20h / 30h) ----
    mov ax, SEG_A
    mov ds, ax
    mov ax, SEG_B
    mov es, ax
    mov esi, 0x0101
    mov edi, 0x0203
    mov ecx, 1000
    SETF 0x00000002
    TSTART
    rep movsb
    TSTOP 1
    REPORT 1
    EXPECT 0, 0x04E9, 0x05EB, 0, 1
    CMPCOPY SEG_A, 0x0101, SEG_B, 0x0203, 250, 1

; ---- 02: REP MOVSW, 1500 words, 21000h -> 32002h ----
    mov ax, SEG_A
    mov ds, ax
    mov ax, SEG_B
    mov es, ax
    mov esi, 0x1000
    mov edi, 0x2002
    mov ecx, 1500
    SETF 0x00000002
    TSTART
    rep movsw
    TSTOP 2
    REPORT 2
    EXPECT 0, 0x1BB8, 0x2BBA, 0, 2
    CMPCOPY SEG_A, 0x1000, SEG_B, 0x2002, 750, 2

; ---- 03: REP MOVSD, 1024 dwords, 22000h -> 36000h ----
    mov ax, SEG_A
    mov ds, ax
    mov ax, SEG_B
    mov es, ax
    mov esi, 0x2000
    mov edi, 0x6000
    mov ecx, 1024
    SETF 0x00000002
    TSTART
    rep movsd
    TSTOP 3
    REPORT 3
    EXPECT 0, 0x3000, 0x7000, 0, 3
    CMPCOPY SEG_A, 0x2000, SEG_B, 0x6000, 1024, 3

; ---- 04: A32 REP MOVSD, 512 dwords, 23000h -> 38004h ----
    mov ax, SEG_A
    mov ds, ax
    mov ax, SEG_B
    mov es, ax
    mov esi, 0x00003000
    mov edi, 0x00008004
    mov ecx, 512
    SETF 0x00000002
    TSTART
    a32 rep movsd
    TSTOP 4
    REPORT 4
    EXPECT 0, 0x3800, 0x8804, 0, 4
    CMPCOPY SEG_A, 0x3000, SEG_B, 0x8004, 512, 4

; ---- 05: REP MOVSD in one page, 256 dwords, 40000h -> 40800h (unchanged) ----
    mov ax, SEG_C
    mov ds, ax
    mov es, ax
    mov esi, 0x0000
    mov edi, 0x0800
    mov ecx, 256
    SETF 0x00000002
    TSTART
    rep movsd
    TSTOP 5
    REPORT 5
    EXPECT 0, 0x0400, 0x0C00, 0, 5
    CMPCOPY SEG_C, 0x0000, SEG_C, 0x0800, 256, 5

; ---- 06: STD, REP MOVSW backwards, 2304 words from 25FFEh / 39FFEh down (pages 25h-24h,
;          39h-38h) ----
    mov ax, SEG_A
    mov ds, ax
    mov ax, SEG_B
    mov es, ax
    mov esi, 0x5FFE
    mov edi, 0x9FFE
    mov ecx, 0x900
    SETF 0x00000002
    std
    TSTART
    rep movsw
    TSTOP 6
    REPORT 6
    cld
    EXPECT 0, 0x4DFE, 0x8DFE, 0x0400, 6
    CMPCOPY SEG_A, 0x4E00, SEG_B, 0x8E00, 0x480, 6

; ---- 07: plain MOVS chain: 8 MOVSB, 8 MOVSW, 8 MOVSD (26000h -> 3A000h), 4 FS: MOVSW from
;          40100h, 4 A32 MOVSD from 26100h, 2 ES: MOVSB from 36110h ----
    mov ax, SEG_B                   ; the destination's tail is checksummed: clear it first
    mov gs, ax
    mov di, 0xA000
    mov cx, 64
    call clear_dwords
    mov ax, SEG_A
    mov ds, ax
    mov ax, SEG_B
    mov es, ax
    mov ax, SEG_C
    mov fs, ax
    mov esi, 0x6000
    mov edi, 0xA000
    mov ecx, 0x11223344
    SETF 0x00000002
    TSTART
%rep 8
    movsb
%endrep
%rep 8
    movsw
%endrep
%rep 8
    movsd
%endrep
    mov esi, 0x0100
%rep 4
    fs movsw
%endrep
    mov esi, 0x6100
%rep 4
    a32 movsd
%endrep
    mov esi, 0x6110
%rep 2
    es movsb
%endrep
    TSTOP 7
    REPORT 7
    EXPECT 0x11223344, 0x6112, 0xA052, 0, 7
    CMPCOPY SEG_A, 0x6000, SEG_B, 0xA000, 14, 7
    CMPCOPY SEG_C, 0x0100, SEG_B, 0xA038, 2, 7
    CMPCOPY SEG_A, 0x6100, SEG_B, 0xA040, 4, 7
    CSUM SEG_B, 0xA000, 21

; ---- 08: REPE CMPSB, 600 bytes 26800h / 3B000h, byte 333 differs ----
    COPY SEG_A, 0x6800, SEG_B, 0xB000, 150
    mov ax, SEG_B
    mov es, ax
    xor byte [es:0xB000 + 333], 0x5A
    mov ax, SEG_A
    mov ds, ax
    mov esi, 0x6800
    mov edi, 0xB000
    mov ecx, 600
    SETF 0x00000002
    TSTART
    repe cmpsb
    TSTOP 8
    REPORT 8
    EXPECT 266, 0x694E, 0xB14E, -1, 8

; ---- 09: REPE CMPSD, 256 equal dwords 27000h / 3C000h ----
    COPY SEG_A, 0x7000, SEG_B, 0xC000, 256
    mov ax, SEG_A
    mov ds, ax
    mov ax, SEG_B
    mov es, ax
    mov esi, 0x7000
    mov edi, 0xC000
    mov ecx, 256
    SETF 0x00000002
    TSTART
    repe cmpsd
    TSTOP 9
    REPORT 9
    EXPECT 0, 0x7400, 0xC400, 0x0044, 9

; ---- 10: REPNE CMPSW, 200 words 27400h / 41000h, all different but word 77 ----
    mov ax, SEG_A
    mov fs, ax
    mov ax, SEG_C
    mov gs, ax
    mov si, 0x7400
    mov di, 0x1000
    mov cx, 200
prep10:
    mov ax, [fs:si]
    xor ax, 0x1111
    mov [gs:di], ax
    add si, 2
    add di, 2
    dec cx
    jnz prep10
    mov ax, [fs:0x7400 + 2 * 77]
    mov [gs:0x1000 + 2 * 77], ax
    mov ax, SEG_A
    mov ds, ax
    mov ax, SEG_C
    mov es, ax
    mov esi, 0x7400
    mov edi, 0x1000
    mov ecx, 200
    SETF 0x00000002
    TSTART
    repne cmpsw
    TSTOP 10
    REPORT 10
    EXPECT 122, 0x749C, 0x109C, 0x0044, 10

; ---- 11: REPE CMPSW with CX = 0: no element, nothing changes ----
    mov esi, 0x7400
    mov edi, 0x1000
    xor ecx, ecx
    SETF 0x00000846
    repe cmpsw
    REPORT 11
    EXPECT 0, 0x7400, 0x1000, 0x0844, 11

; ---- 12: CMPS chain over case 10's strings: 8 CMPSB, 8 CMPSW, 8 CMPSD, flags accumulated ----
    mov esi, 0x7400
    mov edi, 0x1000
    mov ecx, 0x55667788
    xor ebx, ebx
    SETF 0x00000002
    TSTART
%rep 8
    cmpsb
    pushfd
    pop eax
    and eax, FLAGMASK
    rol ebx, 5
    xor ebx, eax
%endrep
%rep 8
    cmpsw
    pushfd
    pop eax
    and eax, FLAGMASK
    rol ebx, 5
    xor ebx, eax
%endrep
%rep 8
    cmpsd
    pushfd
    pop eax
    and eax, FLAGMASK
    rol ebx, 5
    xor ebx, eax
%endrep
    TSTOP 12
    REPORT 12
    EXPECT 0x55667788, 0x7438, 0x1038, -1, 12
    mov eax, ebx
    out DATA_PORT, eax

; ---- 13: STD, REPE CMPSB backwards from 27BFFh / 3DBFFh, 1024 bytes, byte 3DA00h differs ----
    COPY SEG_A, 0x7800, SEG_B, 0xD800, 256
    mov ax, SEG_B
    mov es, ax
    xor byte [es:0xDA00], 0x33
    mov ax, SEG_A
    mov ds, ax
    mov esi, 0x7BFF
    mov edi, 0xDBFF
    mov ecx, 0x400
    SETF 0x00000002
    std
    TSTART
    repe cmpsb
    TSTOP 13
    REPORT 13
    cld
    EXPECT 0x200, 0x79FF, 0xD9FF, -1, 13

; ---- 14: A32 REPE CMPSD, 128 equal dwords (case 9's strings) ----
    mov ax, SEG_B
    mov es, ax
    mov esi, 0x00007000
    mov edi, 0x0000C000
    mov ecx, 128
    SETF 0x00000002
    TSTART
    a32 repe cmpsd
    TSTOP 14
    REPORT 14
    EXPECT 0, 0x7200, 0xC200, 0x0044, 14

; ---- 15: VGA source A0100h (device page, every read misses the L1): REP MOVSD 64 dwords to
;          42000h, REPE CMPSD against the copy, 4 MOVSB from A0300h to 42200h ----
    mov ax, SEG_VGA
    mov ds, ax
    mov ax, SEG_C
    mov es, ax
    mov esi, 0x0100
    mov edi, 0x2000
    mov ecx, 64
    SETF 0x00000002
    TSTART
    rep movsd
    TSTOP 15
    REPORT 15
    EXPECT 0, 0x0200, 0x2100, 0, 15
    CMPCOPY SEG_A, 0x0100, SEG_C, 0x2000, 64, 31   ; reported; judged only through bit 31
    and dword [ss:V_FAIL], 0x7FFFFFFF               ; (the wrap is the bench's, not the CPU's)
    mov ax, SEG_VGA
    mov ds, ax
    mov ax, SEG_C
    mov es, ax
    mov esi, 0x0100
    mov edi, 0x2000
    mov ecx, 64
    SETF 0x00000002
    repe cmpsd
    REPORT 15
    EXPECT 0, 0x0200, 0x2100, 0x0044, 15
    mov esi, 0x0300
    mov edi, 0x2200
%rep 4
    movsb
%endrep
    REPORT 15
    EXPECT 0, 0x0304, 0x2204, -1, 15
    CSUM SEG_C, 0x2200, 1

; ---- 16: XLAT with the table in page 25h while the sidecar holds page 20h (LODSB from 20000h
;          just before); unchanged by the change, but the broken versions BAD=1 and BAD=2 let
;          XLAT's RNI DLY (261) run in the resolve cycle and the check fires ----
    mov ax, SEG_A
    mov ds, ax
    xor esi, esi
    xor edx, edx
    lodsb
    mov bx, 0x5000
    mov al, 0x37
    xlatb
    mov dl, al
    lodsb
    mov bx, 0x5100
    mov al, 0x81
    xlatb
    mov dh, al
    shl edx, 16
    mov si, 0x0040
    lodsb
    mov bx, 0x6200
    mov al, 0xC3
    xlatb
    mov dl, al
    lodsb
    mov bx, 0x7300
    mov al, 0x0F
    xlatb
    mov dh, al
    mov eax, 0x5A000010
    out DATA_PORT, eax
    OUTEDX
    mov al, [0x5037]                ; the same bytes through plain loads
    mov ah, [0x5181]
    shl eax, 16
    mov al, [0x62C3]
    mov ah, [0x730F]
    cmp eax, edx
    je .xlat_ok
    or dword [ss:V_FAIL], (1 << 16)
.xlat_ok:

; ---- 17: LODS / SCAS (unchanged): LODSD after a STOSB to another page, REPNE SCASB ----
    mov ax, SEG_B
    mov es, ax
    mov edi, 0xE000
    mov esi, 0x0200
    mov al, 0x99
    stosb
    lodsd
    mov ebx, eax
    stosb
    lodsd
    xor ebx, eax
    mov ax, SEG_A
    mov es, ax
    mov al, [es:0x0040]
    mov edi, 0x0000
    mov ecx, 0x100
    SETF 0x00000002
    repne scasb
    REPORT 17
    mov eax, ebx
    out DATA_PORT, eax

; ---- end: the fail mask ----
    mov eax, 0x5AFFFFFF
    out DATA_PORT, eax
    mov eax, [ss:V_FAIL]
    out DATA_PORT, eax
    test eax, eax
    jnz .fail
    mov al, 0x01
    out STATUS_PORT, al
    hlt
.fail:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

; ---- subroutines (plain loads and stores only) ----
; DS:BX <- CX dwords of a pattern seeded by EAX
fill_dwords:
    mov [bx], eax
    add eax, 0x9E3779B9
    rol eax, 5
    add bx, 4
    dec cx
    jnz fill_dwords
    ret

; GS:DI <- 0, CX dwords
clear_dwords:
    mov dword [gs:di], 0
    add di, 4
    dec cx
    jnz clear_dwords
    ret

; GS:DI <- FS:SI, CX dwords
copy_dwords:
    mov eax, [fs:si]
    mov [gs:di], eax
    add si, 4
    add di, 4
    dec cx
    jnz copy_dwords
    ret

; EDX <- the number of dwords of FS:SI and GS:DI that differ, CX dwords
cmp_dwords:
    xor edx, edx
.loop:
    mov eax, [fs:si]
    cmp eax, [gs:di]
    je .same
    inc edx
.same:
    add si, 4
    add di, 4
    dec cx
    jnz .loop
    ret

; EDX <- a checksum of CX dwords at GS:DI
csum_dwords:
    xor edx, edx
.loop:
    rol edx, 5
    add edx, [gs:di]
    add di, 4
    dec cx
    jnz .loop
    ret
