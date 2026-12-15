; P2i Lab: p2i_smc_fill.asm: self-modifying code written while its line is on its way from memory.
;
; The prefetcher runs ahead: the line of a routine that follows can already be asked for (the
; instruction cache's fill: some 17 clocks on the board) when the program stores into it, then makes
; a few more stores and jumps there. A 486 runs the new code (the JMP is the branch after the store).
; The instruction cache used to take such stores from a queue of the last three stores to any
; address (l1_icache.sv, the former PATCHQ_DEPTH = 3): with three more stores before the line came
; in, the code store was forgotten, and the line stayed in the cache with its old bytes.
; p2i_smc_hot covers the code store that is still in the data cache's queue when the fill asks memory.
;
; Case k: n NOPs (0-15, the code store meets every phase of the fill), the code store (a word into
; the MOV AX, 1111h in the last dword of case k's target line, not in the cache: 2222h), p more
; stores to other dwords (0-5; the PUSH is one more), a JMP to the target. Three rounds: the first
; with all the code cold, the next two with the cases' code in the cache and the targets out of it.
; The prefetcher only asks for a line when its queue (two lines) has room: the stores that were
; forgotten are those of the line just before the target's, so the target follows at once.
; AX must be 2222h, and 2222h again on a second jump (the line now comes from the cache).
; Port E4: the count of wrong first passes, of wrong second passes, then the first wrong case
; (FFFFh: none). Status E0 = 01 when there is none, else FF.
; The .json runs it with a memory as slow as the board's (mem_latency 6, a dword every 2 clocks).

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
DBASE       equ 0xE000
ERR1        equ 0xF000
ERR2        equ 0xF002
FIRST       equ 0xF004
ROUND       equ 0xF006
TBL         equ 0xF100          ; each case's target (written by the case)
NCASES      equ 96

    jmp near start

times 0x100 - ($ - $$) db 0x90
start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0xFFF0
    mov word [ERR1], 0
    mov word [ERR2], 0
    mov word [FIRST], 0xFFFF
    mov word [ROUND], 3
    mov ecx, 0x22222222
    mov edx, 0x5A5A5A5A
    jmp near cases

; check the case's AX (k in SI): first pass, then the second one through the cache
align 16
check:
    cmp ax, 0x2222
    je .ok1
    inc word [ERR1]
    call note
.ok1:
    xor ax, ax
    call bx                     ; the target again
    cmp ax, 0x2222
    je .ok2
    inc word [ERR2]
    call note
.ok2:
    ret
note:
    cmp word [FIRST], 0xFFFF
    jne .no
    mov [FIRST], si
.no:
    ret

; FCASE k, nops, post
%macro FCASE 3
align 16
    mov si, %1
    mov bx, %%target
    mov [TBL + 2 * %1], bx
    xor ax, ax
    jmp short %%go
align 16
%%go:
    times %2 nop
    mov [%%target + 1], cx      ; the code store
%assign i 0
%rep %3
    mov [DBASE + 4 * i], dx     ; more stores, each to its own dword
%assign i i + 1
%endrep
    push word %%back
    jmp short %%target
    times ((12 - ($ - $$)) & 15) nop    ; the next last dword of a line, the last to come in
%%target:
    mov ax, 0x1111
    ret
align 16
%%back:
    call check
%endmacro

cases:
%assign k 0
%assign p 0
%rep 6
%assign n 0
%rep 16
    FCASE k, n, p
%assign k k + 1
%assign n n + 1
%endrep
%assign p p + 1
%endrep

    dec word [ROUND]
    jz .end
    ; the targets get their old bytes back: these stores also take their lines out of the
    ; instruction cache, while the cases' own code stays there for the next round
    xor di, di
.back:
    mov bx, [TBL + di]
    mov word [bx + 1], 0x1111
    add di, 2
    cmp di, 2 * NCASES
    jne .back
    out 0x80, al                ; (I/O: every store is in memory)
    jmp near cases
.end:
    mov ax, [ERR1]
    out DATA_PORT, ax
    mov ax, [ERR2]
    out DATA_PORT, ax
    mov ax, [FIRST]
    out DATA_PORT, ax
    mov ax, [ERR1]
    or ax, [ERR2]
    mov al, 0x01
    jz .pass
    mov al, 0xFF
.pass:
    out STATUS_PORT, al
    hlt
