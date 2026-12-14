; P2i Lab: the double fault and the shutdown of faults raised while an exception is being delivered, protected
; mode, 16-bit code and 16-bit interrupt gates, ring 0 and ring 3.
;
; IDT entry 9 is present but not a gate, so INT 09h raises #GP(4Ah) (9 * 8 + 2) before anything is pushed; the
; delivery of that #GP then meets a second fault. A contributory fault (#TS, #NP, #SS, #GP) met while a contributory
; fault is being delivered gives #DF, error code 0, and any such fault while #DF is being delivered shuts the
; processor down (the board then resets it); after a benign event (an INT n, #UD) the second fault is delivered
; normally (Intel486 Programmer's Reference Manual, interrupt 8 and its double-fault table; i386 manual, 9.8.8).
;
; Port E4, seven words per case: the vector of the handler that ran, the error code, the IP and CS it pushed, the
; bytes the processor pushed on the ring-0 stack (8: the same privilege, 12: from ring 3), then the SP and SS it
; pushed from ring 3 (0, 0 otherwise). A handler that should not run reports its vector and sets status FFh.
; Expected:
;   0 INT 09h                                            #GP(4Ah) (the control)
;   1 IDT limit 67h (gate 13 lies past it), INT 09h      #DF(0)
;   2 gate 13 not present, INT 09h                       #DF(0)
;   3 ring 3, SS limit 0FFFh, SP 2, gate 13 to a conforming ring-0 segment (no stack switch), INT 09h: the #GP
;     frame does not fit                                 #DF(0) through gate 8, from ring 3 (SS 43h, SP 2)
;   4 INT 05h, gate 5 to a not-present code segment      #NP(48h) (an INT n is benign)
;   5 UD2 with gate 6 not present                        #NP(33h) (6 * 8 + 2 + EXT; #UD is benign)
;   6 IDT limit 07h, INT 20h: #GP(102h), its gate 13 past the limit (#DF), gate 8 past the limit: shutdown
; The test passes at the shutdown (expect_triple_fault); entry 20h, past the limit, is a gate to v20, which fails.
;
; Why: z486 gave #DF only for a fault its hardware detects (a segment limit, a page fault) during the delivery of
; another such fault. The faults its microcode raises (the gate and descriptor tests: cases 1, 2, the delivery of
; INT 09h's #GP in 0-3) were delivered after the first one, without end when the second fault met the same gate
; again; case 3 (a hardware #SS during the delivery of a microcode #GP) gave #SS.
BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
IMG         equ 0x10000             ; the image's linear address (CS = 1000h at the start)
NVEC        equ 0x21                ; IDT entries 00h-20h

SEL_CODE0   equ 0x08                ; ring-0 USE16 code
SEL_DATA0   equ 0x10                ; ring-0 data
SEL_STACK0  equ 0x18                ; ring-0 stack, base 30000h
SEL_TSS     equ 0x20                ; 386 TSS: SS0:ESP0 = 18h:STACK0_TOP
SEL_CONF0   equ 0x28                ; ring-0 USE16 code, conforming
SEL_CODE3   equ 0x33                ; ring-3 USE16 code
SEL_STACK3  equ 0x43                ; ring-3 stack, base 40000h, limit 0FFFh
SEL_NPCODE  equ 0x48                ; ring-0 USE16 code, not present
STACK0_TOP  equ 0xF000
STACK3_SP   equ 0x0002              ; the 8-byte #GP frame wraps past the limit below it

%macro DESC 4
    dw (%2) & 0xFFFF
    dw (%1) & 0xFFFF
    db ((%1) >> 16) & 0xFF
    db %3
    db (((%2) >> 16) & 0x0F) | ((%4) << 4)
    db ((%1) >> 24) & 0xFF
%endmacro

%macro CASE 0
    %push case
    mov word [next], %$after
    mov sp, STACK0_TOP
%endmacro

%macro CASEND 0
    jmp fail                        ; the case's instruction returned: no fault
%$after:
    %pop
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    lgdt [gdt_desc]
    lidt [idt_full]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp SEL_CODE0:pm

pm: mov ax, SEL_DATA0
    mov ds, ax
    mov es, ax
    mov ax, SEL_STACK0
    mov ss, ax
    mov sp, STACK0_TOP
    mov ax, SEL_TSS
    ltr ax

    CASE                            ; 0: the control
    int 0x09
    CASEND

    lidt [idt_67]                   ; 1: gate 13 past the IDT limit
    CASE
    int 0x09
    CASEND
    lidt [idt_full]

    mov byte [idt + 13 * 8 + 5], 0x06   ; 2: gate 13 not present
    CASE
    int 0x09
    CASEND
    mov byte [idt + 13 * 8 + 5], 0x86

    mov word [idt + 13 * 8 + 2], SEL_CONF0  ; 3: ring 3, gate 13 to a conforming segment
    CASE
    push word SEL_STACK3
    push word STACK3_SP
    push word 0x0002                ; FLAGS: IOPL 0, IF 0
    push word SEL_CODE3
    push word r3_int09
    iret
    CASEND
    mov word [idt + 13 * 8 + 2], SEL_CODE0

    CASE                            ; 4: INT 05h, its gate's segment not present
    int 0x05
    CASEND

    mov byte [idt + 6 * 8 + 5], 0x06    ; 5: UD2, gate 6 not present
    CASE
    ud2
    CASEND
    mov byte [idt + 6 * 8 + 5], 0x86

    lidt [idt_07]                   ; 6: the shutdown
    mov word [next], fail
    mov sp, STACK0_TOP
    int 0x20
    jmp fail

r3_int09:
    int 0x09                        ; CPL 3
    jmp $

; the handlers: push the vector, then report
v08:push word 0x08
    jmp report
v0a:push word 0x0A
    jmp report
v0b:push word 0x0B
    jmp report
v0c:push word 0x0C
    jmp report
v0d:push word 0x0D
    jmp report
v05:mov ax, 0x05                    ; gate 5's segment is not present: never runs
    jmp failv
v06:mov ax, 0x06                    ; #UD went through its not-present gate
    jmp failv
v20:mov ax, 0x20                    ; INT 20h went through the gate past the IDT limit
    jmp failv
bad:mov ax, 0xFF
    jmp failv

; [SS:SP]: the vector, then the processor's frame: error code, IP, CS, FLAGS (, SP, SS from ring 3)
report:
    mov bp, sp
    mov ax, SEL_DATA0
    mov ds, ax
    mov dx, DATA_PORT
    mov ax, [ss:bp]
    out dx, ax
    mov ax, [ss:bp + 2]
    out dx, ax
    mov ax, [ss:bp + 4]
    out dx, ax
    mov ax, [ss:bp + 6]
    out dx, ax
    mov cx, STACK0_TOP - 2
    sub cx, bp                      ; the bytes the processor pushed
    mov ax, cx
    out dx, ax
    xor ax, ax
    xor bx, bx
    cmp cx, 12
    jne .same
    mov ax, [ss:bp + 10]
    mov bx, [ss:bp + 12]
.same:
    out dx, ax
    mov ax, bx
    out dx, ax
    mov ax, SEL_STACK0
    mov ss, ax
    mov sp, STACK0_TOP
    jmp [next]

fail:
    mov ax, 0xEE                    ; a case's instruction completed
failv:
    mov dx, SEL_DATA0
    mov ds, dx
    mov dx, DATA_PORT
    out dx, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

align 4
next:       dw 0
gdt_desc:   dw gdt_end - gdt - 1
            dd IMG + gdt
idt_full:   dw NVEC * 8 - 1
            dd IMG + idt
idt_67:     dw 0x67                 ; gates 00h-0Ch
            dd IMG + idt
idt_07:     dw 0x07                 ; gate 00h
            dd IMG + idt

align 8
gdt:
    dq 0
    DESC IMG, 0xFFFF, 0x9A, 0x0                 ; 08 ring-0 USE16 code
    DESC IMG, 0xFFFF, 0x92, 0x0                 ; 10 ring-0 data
    DESC 0x30000, 0xFFFF, 0x92, 0x0             ; 18 ring-0 stack
    DESC IMG + (tss - $$), 0x67, 0x89, 0x0      ; 20 386 TSS
    DESC IMG, 0xFFFF, 0x9E, 0x0                 ; 28 ring-0 USE16 code, conforming
    DESC IMG, 0xFFFF, 0xFA, 0x0                 ; 30 ring-3 USE16 code
    DESC IMG, 0xFFFF, 0xF2, 0x0                 ; 38 ring-3 data (unused)
    DESC 0x40000, 0x0FFF, 0xF2, 0x0             ; 40 ring-3 stack, limit 0FFFh
    DESC IMG, 0xFFFF, 0x1A, 0x0                 ; 48 ring-0 USE16 code, not present
gdt_end:

align 8
idt:
%assign v 0
%rep NVEC
%if v == 5
    dw v05, SEL_NPCODE
    db 0, 0x86
%elif v == 6
    dw v06, SEL_CODE0
    db 0, 0x86
%elif v == 8
    dw v08, SEL_CODE0
    db 0, 0x86
%elif v == 9
    dw bad, SEL_CODE0
    db 0, 0x80                      ; present, system type 0: not a gate
%elif v == 10
    dw v0a, SEL_CODE0
    db 0, 0x86
%elif v == 11
    dw v0b, SEL_CODE0
    db 0, 0x86
%elif v == 12
    dw v0c, SEL_CODE0
    db 0, 0x86
%elif v == 13
    dw v0d, SEL_CODE0
    db 0, 0x86
%elif v == 0x20
    dw v20, SEL_CODE0
    db 0, 0x86
%else
    dw bad, SEL_CODE0
    db 0, 0x86
%endif
    dw 0
%assign v v+1
%endrep

align 4
tss:
    dd 0                            ; back link
    dd STACK0_TOP                   ; ESP0
    dd SEL_STACK0                   ; SS0
    times 0x68 - 12 db 0
