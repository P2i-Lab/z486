; P2i Lab: p2i_smc_hot.asm: self-modifying code written by a store that is still in the data
; cache's store queue when the instruction cache fills its line, behind later stores, with the
; stores' own code already in the instruction cache.
;
; The instruction cache patches a line fill with the last three stores it saw (l1_icache.sv,
; PATCHQ_DEPTH = 3): a store that waits in the data cache's store queue (8 entries) behind three
; or more later stores is not among them, and a fill that reads memory before that store has
; drained returns the old code. A 486 runs the new code (the CALL is the branch after the store).
; p2i_smc_deep runs the same sequences straight through, its code read from memory as it goes:
; the stores then leave one by one and the queue never holds the code store behind three others.
; Here each case runs twice from the same bytes: a dry pass (the code store writes a data dword,
; the CALL goes to a routine already cached) loads the case's code into the instruction cache,
; then the live pass issues the stores back to back.
;
; Case k (0-127): form f = k / 64, npre = (k % 64) / 8 data stores, the code store (case k's
; routine line, never fetched before: MOV AX,1111h / RET becomes MOV AX,2222h / RET), npost =
; k % 8 data stores, then the call (its push is one more store):
;   f 0: CALL BX (the target is known when the CALL executes)
;   f 1: CALL [SI] (a near pointer in a table of the binary: no store)
; AX must be 2222h. Port E4: the 128 AX values, then the error count. Status E0 = 01 when every
; case ran the new routine, else FF. The store queue only backs up when memory writes are slow:
; run it with +mem_wr_latency=4 (the board's 4 cycles a dword) and 7 as well.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
STACK_TOP   equ 0xFFF0
ERRS        equ 0xBFF0          ; error count (word)
DRYDATA     equ 0xBFE0          ; the dry pass's code store goes here
REC         equ 0xC000          ; AX of each case (128 words)
TBL         equ 0xC200          ; the routine of each case (128 near pointers, in the binary)
PDUMMY      equ 0xC300          ; the dry pass's pointer (to dummy)
TBASE       equ 0x5000          ; case k's routine line: TBASE + 0x80 k (0x5000-0x8FFF)
DBASE       equ 0xD000          ; data stores: DBASE + 0x40 (k % 32)
NCASES      equ 128

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, STACK_TOP
    mov word [ERRS], 0
    mov ecx, 0xC32222B8         ; B8 22 22 C3: MOV AX,2222h / RET
    mov eax, 0x55AA55AA
    call dummy                  ; dummy's line in the instruction cache
    jmp near cases

dummy:
    mov ax, 0x3333
    ret

; HCASE k, form, npre, npost
%macro HCASE 4
    mov di, DBASE + 0x40 * (%1 % 32)
    mov dx, 2
%%pass:
    mov bp, DRYDATA
    mov bx, dummy
    mov si, PDUMMY
    cmp dx, 1
    jne %%go
    mov bp, TBASE + 0x80 * %1
    mov bx, bp
    mov si, TBL + 2 * %1
%%go:
%assign i 0
%rep %3
    mov [di + 4 * i], eax
%assign i i + 1
%endrep
    mov [bp], ecx               ; the code store (dry pass: DRYDATA)
%assign i 0
%rep %4
    mov [di + 0x20 + 4 * i], eax
%assign i i + 1
%endrep
%if %2 == 0
    call bx
%else
    call [si]
%endif
    dec dx
    jnz %%pass
    mov [REC + 2 * %1], ax
    cmp ax, 0x2222
    je %%ok
    inc word [ERRS]
%%ok:
%endmacro

cases:
%assign k 0
%rep NCASES
%assign form k / 64
%assign npre (k % 64) / 8
%assign npost k % 8
    HCASE k, form, npre, npost
%assign k k + 1
%endrep

    ; the records, the error count, then the status, computed (a wild jump to the OUT does not pass)
    mov si, REC
    mov cx, NCASES
    mov dx, DATA_PORT
report:
    lodsw
    out dx, ax
    loop report
    mov ax, [ERRS]
    out dx, ax
    neg ax                      ; CF = 1 unless 0
    sbb al, al                  ; 00 or FF
    or al, 0x01                 ; 01 or FF
    out STATUS_PORT, al
    hlt

; the routine lines (the old routine: MOV AX,1111h / RET)
    times TBASE - ($ - $$) db 0x90
%rep NCASES
    db 0xB8, 0x11, 0x11, 0xC3
    times 0x80 - 4 db 0x90
%endrep
; the pointer table (form 1), then the dry pass's pointer
    times TBL - ($ - $$) db 0
%assign k 0
%rep NCASES
    dw TBASE + 0x80 * k
%assign k k + 1
%endrep
    times PDUMMY - ($ - $$) db 0
    dw dummy
