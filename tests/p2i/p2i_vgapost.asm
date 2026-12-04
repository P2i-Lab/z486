; p2i_vgapost.asm - P2i Lab: the check of the posted VGA memory writes of the Fast core (bus_unit.sv,
; vgapost). Writes into the VGA aperture (A0000-BFFFF, a device page: around the L1, now through a
; four-entry queue in the Fast core) of every size, aligned and across a dword, one after another
; (a full queue), then reads of the same bytes right behind them (a read must wait for the queue),
; a REP MOVSD from VGA memory to VGA memory four bytes further on (each read takes the dword the
; previous turn wrote), REP STOSD / STOSB, a stack in VGA memory (PUSH / POP), XCHG with VGA
; memory, an OUT between writes; with paging on, then off (the early write path), then on again.
; Each part writes words to port E4: the values read back and checksums of the copies.
;
; The check is the comparison of two cores word for word: the Fast core against the same core
; with +p2i_vgapost_off (the handshake of every other core), at the bench's default memory and
; with +mem_wr_latency=7 (a write keeps the memory busy, so the queue fills). Status port E0: 01
; at the end. The bench has 512 KB: a read above wraps, and +mem_wrap_writes (the .json) makes
; a write there wrap the same way, so VGA A0000h-A2FFFh lands on 20000h-22FFFh (left unused
; here: page tables at 0, code at 10000h, BUF at 48000h, the stack below 70000h).
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
VGA         equ 0x000A0000
BUF         equ 0x00048000
times 0x400 - ($ - $$) db 0xCC
start:
    mov esp, 0x00070000
    cld
    call parts                      ; paging on
    ; paging off: the code, data and stack are identity mapped, so the same linear addresses hold
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    jmp .off
.off:
    call parts
    mov eax, cr0
    or eax, 0x80000000
    mov cr0, eax
    jmp .on
.on:
    call parts
    mov al, 1
    out STATUS_PORT, al
    hlt

; emit EAX to the data port (EDX kept)
emit:
    push edx
    mov dx, DATA_PORT
    out dx, eax
    pop edx
    ret

; csum: EAX = checksum of ECX dwords at ESI (ESI, ECX used)
csum:
    xor eax, eax
.l:
    rol eax, 5
    xor eax, [esi]
    add esi, 4
    dec ecx
    jnz .l
    ret

parts:
    ; (1) REP STOSD of 64 dwords into VGA memory, a REP MOVSD back to RAM, its checksum
    mov edi, VGA
    mov eax, 0x5A0F3C01
    mov ecx, 64
    rep stosd
    mov esi, VGA
    mov edi, BUF
    mov ecx, 64
    rep movsd
    mov esi, BUF
    mov ecx, 64
    call csum
    call emit
    ; (2) two bytes to one address, then its read: the second write wins
    mov byte [VGA + 0x1000], 0x11
    mov byte [VGA + 0x1000], 0x22
    movzx eax, byte [VGA + 0x1000]
    call emit
    ; (3) a dword, a word and a byte over it, then the dword
    mov dword [VGA + 0x1010], 0x01020304
    mov word [VGA + 0x1011], 0xAABB
    mov byte [VGA + 0x1013], 0xCC
    mov eax, [VGA + 0x1010]
    call emit
    ; (4) a dword and a word across a dword boundary, then the two dwords
    mov dword [VGA + 0x1020], 0
    mov dword [VGA + 0x1024], 0
    mov dword [VGA + 0x1023], 0x11223344
    mov word [VGA + 0x1027], 0x5566
    mov eax, [VGA + 0x1020]
    call emit
    mov eax, [VGA + 0x1024]
    call emit
    ; (5) eight dwords back to back (the queue full), then the first one and the sum of all
    mov eax, 0x10000001
    mov [VGA + 0x1100], eax
    inc eax
    mov [VGA + 0x1104], eax
    inc eax
    mov [VGA + 0x1108], eax
    inc eax
    mov [VGA + 0x110C], eax
    inc eax
    mov [VGA + 0x1110], eax
    inc eax
    mov [VGA + 0x1114], eax
    inc eax
    mov [VGA + 0x1118], eax
    inc eax
    mov [VGA + 0x111C], eax
    mov eax, [VGA + 0x1100]
    call emit
    mov esi, VGA + 0x1100
    mov ecx, 8
    call csum
    call emit
    ; (6) writes with an OUT between them, then the reads
    mov dword [VGA + 0x1200], 0xDEAD0001
    mov dword [VGA + 0x1204], 0xDEAD0002
    mov eax, 0x0000E4E4
    call emit
    mov dword [VGA + 0x1200], 0xBEEF0003
    mov eax, [VGA + 0x1200]
    call emit
    mov eax, [VGA + 0x1204]
    call emit
    ; (7) XCHG with VGA memory (a locked read and write)
    mov dword [VGA + 0x1300], 5
    mov eax, 7
    xchg [VGA + 0x1300], eax
    call emit
    mov eax, [VGA + 0x1300]
    call emit
    ; (8) REP MOVSD from VGA memory to VGA memory 4 bytes on: every turn reads the dword the
    ; previous one wrote (the first dword fills the 17), then the checksum
    mov dword [VGA + 0x1400], 0x0BADF00D
    mov esi, VGA + 0x1400
    mov edi, VGA + 0x1404
    mov ecx, 16
    rep movsd
    mov esi, VGA + 0x1400
    mov ecx, 17
    call csum
    call emit
    ; (9) REP STOSB of 13 bytes from an odd address, then REP MOVSB of 13 bytes VGA to VGA one on
    mov edi, VGA + 0x1501
    mov al, 0x7E
    mov ecx, 13
    rep stosb
    mov byte [VGA + 0x1501], 0x3C
    mov esi, VGA + 0x1501
    mov edi, VGA + 0x1502
    mov ecx, 13
    rep movsb
    mov esi, VGA + 0x1500
    mov ecx, 5
    call csum
    call emit
    ; (10) a stack in VGA memory: PUSH, POP, CALL / RET there
    mov ebp, esp
    mov esp, VGA + 0x2000
    push dword 0x12345678
    push dword 0x9ABCDEF0
    call .vsub
    pop eax
    pop ebx
    mov esp, ebp
    call emit
    mov eax, ebx
    call emit
    mov eax, [VGA + 0x1FF8]
    call emit
    ; (11) a store and a load of RAM between VGA writes (the queue does not hold them)
    mov dword [VGA + 0x1600], 0x600D0001
    mov dword [BUF + 0x400], 0x600D0002
    mov dword [VGA + 0x1604], 0x600D0003
    mov eax, [BUF + 0x400]
    add eax, [VGA + 0x1600]
    add eax, [VGA + 0x1604]
    call emit
    ret
.vsub:
    mov dword [esp + 4], 0x0F0F0F0F    ; over the pushed 9ABCDEF0
    ret
