; P2i Lab: far transfers between code segments whose base, size or limit differ
; (16-bit protected mode, ring 0).
;
; JMP FAR and CALL FAR (direct and through memory, 16- and 32-bit forms), RETF, IRET and
; IRETD, from the program's segment 08h to code segments 18h (base +1000h), 20h (32-bit, base
; +2000h), 28h (limit 8FFh, base +3000h) and 30h (conforming, base +4000h), and from 18h on
; to 20h. Every target descriptor has its Accessed bit set, so the core ends each load
; without the descriptor write. A load that left the previous segment's base in the cache
; runs into CCh filler (INT3: every unused byte of each segment's area is CCh); a stale size
; decodes the 32-bit code as 16-bit code (its MOV EAX / SHR EAX check fails); a stale limit
; misses the #GP of case 10.
;
; Port E4: C000h + the case number before each case, then the target's words: AX after
; MOV EAX, 20202020h / SHR EAX, 16 in segment 20h (2020h), the target's marker, the vector
; and error code of the #GP of case 10. 7777h at the end. Status port E0 = 01 at the end;
; FF after EEEEh + the vector of an unexpected interrupt, or BAD0h + AX after a wrong value.
BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
STACK0      equ 0x5F00
L           equ 0x0800                  ; where each target segment's entries start

%macro CASE 1
    mov ax, 0xC000 + %1
    out dx, ax
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    xor eax, eax
    mov ax, cs
    shl eax, 4
    mov bx, gdt + 8
    mov cx, (gdt_end - gdt) / 8 - 1
rebase:
    call rebase1
    add bx, 8
    loop rebase
    mov edx, eax
    add edx, gdt
    mov [gdtr + 2], edx
    mov edx, eax
    add edx, idt
    mov [idtr + 2], edx
    lgdt [gdtr]
    lidt [idtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x08:pm
rebase1:                                ; descriptor at BX: base += EAX
    xor edx, edx
    mov dh, [bx + 7]
    mov dl, [bx + 4]
    shl edx, 16
    mov dx, [bx + 2]
    add edx, eax
    mov [bx + 2], dx
    shr edx, 16
    mov [bx + 4], dl
    mov [bx + 7], dh
    ret

pm: mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, STACK0
    mov dx, DATA_PORT
    CASE 1
    jmp 0x18:L + 0x00                   ; JMP FAR ptr16:16
back1:
    CASE 2
    call 0x18:L + 0x10                  ; CALL FAR ptr16:16, RETF
    CASE 3
    jmp far [fp3]                       ; JMP FAR m16:16; the target leaves by JMP FAR m16:16
back3:
    CASE 4
    call far [fp4]                      ; CALL FAR m16:16, RETF
    CASE 5
    pushf                               ; IRET
    push word 0x18
    push word L + 0x40
    iret
back5:
    CASE 6
    jmp dword 0x20:L + 0x000            ; JMP FAR ptr16:32 to the 32-bit segment
back6:
    CASE 7
    call dword 0x20:L + 0x040           ; CALL FAR ptr16:32, 32-bit RETF
    CASE 8
    pushfd                              ; IRETD
    push dword 0x20
    push dword L + 0x080
    iretd
back8:
    CASE 9
    jmp 0x18:L + 0x50                   ; to 18h, from there to 20h, then back
back9:
    CASE 10
    mov word [cont], back10
    jmp 0x28:L + 0x00                   ; limit 8FFh: its near JMP to A00h faults
back10:
    mov word [cont], 0
    mov ax, [gp_seen]
    cmp ax, 1
    jne bad
    CASE 11
    call 0x30:L + 0x00                  ; conforming segment, RETF
    CASE 12
    call far [fp12]                     ; CALL FAR m16:16 to the 32-bit segment, 16-bit RETF
    mov ax, 0x7777
    out dx, ax
    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $
bad:                                    ; AX: the wrong value
    push ax
    mov ax, 0xBAD0
    out dx, ax
    pop ax
    out dx, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

; every vector: a 5-byte stub pushes its number; the #GP of case 10 is reported and the
; program goes on at [cont], any other interrupt ends it
stubs:
%assign v 0
%rep 0x20
    push byte v
    jmp near unexp
%assign v v + 1
%endrep
unexp:
    pop ax                              ; the vector
    cmp ax, 0x0D
    jne .end
    cmp word [cont], 0
    je .end
    pop bx                              ; the error code
    out dx, ax
    mov ax, bx
    out dx, ax
    mov word [gp_seen], 1
    mov sp, STACK0
    jmp word [cont]
.end:
    push ax
    mov ax, 0xEEEE
    out dx, ax
    pop ax
    out dx, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

align 2
fp3:      dw L + 0x20, 0x18
fp4:      dw L + 0x30, 0x18
fp12:     dw L + 0x100, 0x20
bk3:      dw back3, 0x08
cont:     dw 0
gp_seen:  dw 0
align 4
gdtr:     dw gdt_end - gdt - 1
          dd gdt
idtr:     dw idt_end - idt - 1
          dd idt
align 8
gdt:      dq 0
          dw 0xFFFF, 0x0000                 ; 08h: 16-bit code, the program
          db 0x00, 0x9B, 0x00, 0x00
          dw 0xFFFF, 0x0000                 ; 10h: 16-bit data, the program
          db 0x00, 0x93, 0x00, 0x00
          dw 0xFFFF, 0x1000                 ; 18h: 16-bit code, base +1000h
          db 0x00, 0x9B, 0x00, 0x00
          dw 0xFFFF, 0x2000                 ; 20h: 32-bit code, base +2000h
          db 0x00, 0x9B, 0x40, 0x00
          dw 0x08FF, 0x3000                 ; 28h: 16-bit code, limit 8FFh, base +3000h
          db 0x00, 0x9B, 0x00, 0x00
          dw 0xFFFF, 0x4000                 ; 30h: 16-bit conforming code, base +4000h
          db 0x00, 0x9F, 0x00, 0x00
gdt_end:
align 8
idt:
%assign v 0
%rep 0x20
          dw stubs + 5 * v, 0x08
          db 0, 0x86
          dw 0
%assign v v + 1
%endrep
idt_end:
%if ($ - $$) > L
%error "the program reaches the entries"
%endif

; segment 18h: base +1000h, entries 10h apart from L
times 0x1000 + L - ($ - $$) db 0xCC
    mov ax, 0x1801                      ; case 1
    out dx, ax
    jmp 0x08:back1
times 0x1000 + L + 0x10 - ($ - $$) db 0xCC
    mov ax, 0x1802                      ; case 2
    out dx, ax
    retf
times 0x1000 + L + 0x20 - ($ - $$) db 0xCC
    mov ax, 0x1803                      ; case 3
    out dx, ax
    jmp far [bk3]
times 0x1000 + L + 0x30 - ($ - $$) db 0xCC
    mov ax, 0x1804                      ; case 4
    out dx, ax
    retf
times 0x1000 + L + 0x40 - ($ - $$) db 0xCC
    mov ax, 0x1805                      ; case 5
    out dx, ax
    jmp 0x08:back5
times 0x1000 + L + 0x50 - ($ - $$) db 0xCC
    mov ax, 0x1809                      ; case 9: on to 20h
    out dx, ax
    jmp 0x20:L + 0x0C0

; segment 20h: 32-bit, base +2000h, entries 40h apart from L
times 0x2000 + L - ($ - $$) db 0xCC
BITS 32
%macro D32 1                            ; the size check, then the marker
    mov eax, 0x20202020
    shr eax, 16
    out dx, ax
    cmp ax, 0x2020
    je %%ok
    jmp 0x08:bad
%%ok:
    mov ax, %1
    out dx, ax
%endmacro
    D32 0x2006                          ; case 6
    jmp 0x08:back6
times 0x2000 + L + 0x040 - ($ - $$) db 0xCC
    D32 0x2007                          ; case 7
    retf
times 0x2000 + L + 0x080 - ($ - $$) db 0xCC
    D32 0x2008                          ; case 8
    jmp 0x08:back8
times 0x2000 + L + 0x0C0 - ($ - $$) db 0xCC
    D32 0x2009                          ; case 9
    jmp 0x08:back9
times 0x2000 + L + 0x100 - ($ - $$) db 0xCC
    D32 0x200C                          ; case 12
    o16 retf
BITS 16

; segment 28h: limit 8FFh, base +3000h
times 0x3000 + L - ($ - $$) db 0xCC
    mov ax, 0x2810                      ; case 10
    out dx, ax
    jmp near 0x3000 + 0x0A00            ; offset A00h of this segment: beyond its limit

; segment 30h: conforming, base +4000h
times 0x4000 + L - ($ - $$) db 0xCC
    mov ax, 0x3011                      ; case 11
    out dx, ax
    retf
times 0x5000 - ($ - $$) db 0xCC
