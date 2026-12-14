; P2i Lab: descriptor-table limits (GDT, LDT, IDT) and the code-segment limit of far transfers, protected mode,
; ring 0, 16-bit code.
;
; The GDT limit is 37h (selectors 00h-30h). Valid descriptors lie right after it in memory (38h: data, 40h: code,
; 48h: an LDT); one lies after the LDT's limit (LDT limit 0Fh: selectors 04h and 0Ch; a valid data descriptor at 14h)
; and one after the IDT's limit (IDT limit FFh: vectors 00h-1Fh; a valid interrupt gate for vector 20h). A selector
; whose descriptor is not wholly within its table's limit gives #GP(selector) (error code: the selector, RPL bits
; clear) and an INT n beyond the IDT limit #GP(n * 8 + 2), never a load of what lies past the table; after LLDT 0
; every LDT selector gives #GP(selector). Descriptor 28h is a 16-bit readable code segment of limit 00FFh (base: the
; image + 1000h); 30h is a call gate to 40h:t.
;
; Port E4, five words per case: the vector of the fault (0: none), its error code, the CS and IP it pushed (0 when
; none), then STACK_TOP - SP when it was taken (bytes still on the stack). A transfer that lands where it should not
; reports 7A7Ah and its CS (after 2828h when it ran past the limit of 28h).
; Expected (Intel486 and i386 programmer's reference manuals):
;   1 MOV DS, 38h              #GP(38h)                 2 MOV SS, 38h            #GP(38h)
;   3 POP DS (38h)             #GP(38h), 2 bytes left   4 LES DI, 38h:0          #GP(38h)
;   5 CALL 40h:t               #GP(40h)                 6 JMP 40h:t              #GP(40h)
;   7 RETF to 40h:t            #GP(40h), 4 bytes left   8 MOV DS, 18h            no fault
;   9 LLDT 20h, MOV DS, 14h    #GP(14h)                10 MOV DS, 0Ch (LDT)      no fault
;  11 GDT limit 2Eh, MOV ES, 28h   #GP(28h)            12 GDT limit 2Fh, MOV ES, 28h   no fault
;  13 LLDT 0, MOV DS, 04h      #GP(04h)
;  14 CALL 28h:0100h           #GP(0) at the CALL      15 JMP 28h:0100h         #GP(0) at the JMP
;  16 RETF to 28h:0100h        #GP(0) at the RETF, 4 bytes left
;  17 CALL 30h:0 (call gate to 40h:t)   #GP(40h)       18 LLDT 48h              #GP(48h)
;  19 INT 20h                  #GP(102h) at the INT
;  20 INT 1Fh (IDT entry 1Fh: not a gate)            #GP(0FAh) at the INT
; Status port E0 = 01 at the end.
;
; Why: z486 checked a table's limit only for LAR/LSL/VERR/VERW. Before the P2i Lab checks, the selectors of
; cases 1-7, 9, 11, 13, 17 and 18 loaded what lies past their table and INT 20h went through the gate past the
; IDT limit. z486 still differs on 14-16 (the #GP(0) comes from the target's first instruction: CS:IP
; 28h:0100h, the CALL's return address pushed, the RETF's words popped) and on 17 (EXT set in the error code:
; the 386 microcode's call-gate path sets the hardware-interrupt flag at 5B9, which the fault code reads).
BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
STACK_TOP   equ 0x1F00
NVEC        equ 0x21                ; IDT entries in memory; the IDT limit covers 20h of them

%macro CASE 0
    %push case
    mov word [next], %$after
%endmacro

%macro NOFAULT 0
    call nofault
%endmacro

%macro CASEND 0
%$after:
    %pop
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, STACK_TOP
    xor eax, eax
    mov ax, cs
    shl eax, 4                      ; the linear address of this image
    mov [imgbase], eax
    mov bx, gdt + 8                 ; descriptor bases are relative to the image (not the gate at 30h)
    mov cx, 5
    call rebase
    mov bx, gdt + 0x38
    mov cx, (gdt_all_end - gdt - 0x38) / 8
    call rebase
    mov bx, ldt
    mov cx, (ldt_all_end - ldt) / 8
    call rebase
    mov di, idt                     ; vectors 0-20h: bad, but 6, 10-13 and 20h
    xor si, si
fillidt:
    mov ax, bad
    cmp si, 6
    jne .n6
    mov ax, v06
.n6:cmp si, 10
    jne .n10
    mov ax, v10
.n10:
    cmp si, 11
    jne .n11
    mov ax, v11
.n11:
    cmp si, 12
    jne .n12
    mov ax, v12
.n12:
    cmp si, 13
    jne .n13
    mov ax, v13
.n13:
    cmp si, 0x20
    jne .n20
    mov ax, v20
.n20:
    mov [di], ax
    mov word [di + 2], 0x08
    mov word [di + 4], 0x8600       ; present, DPL 0, 16-bit interrupt gate
    cmp si, 0x1F
    jne .g
    mov word [di + 4], 0x8000       ; 1Fh: present, system type 0: not a gate
.g: mov word [di + 6], 0
    add di, 8
    inc si
    cmp si, NVEC
    jb fillidt
    mov edx, [imgbase]
    add edx, gdt
    mov [gdtr + 2], edx
    mov [gdtr2e + 2], edx
    mov [gdtr2f + 2], edx
    mov edx, [imgbase]
    add edx, idt
    mov [idtr + 2], edx
    lgdt [gdtr]
    lidt [idtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x08:pm

pm: mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov sp, STACK_TOP

    CASE                            ; 1
    mov ax, 0x38
    mov ds, ax
    NOFAULT
    CASEND
    CASE                            ; 2
    mov ax, 0x38
    mov ss, ax
    NOFAULT
    CASEND
    CASE                            ; 3
    push word 0x38
    pop ds
    NOFAULT
    CASEND
    CASE                            ; 4
    les di, [p38]
    NOFAULT
    CASEND
    CASE                            ; 5
    call 0x40:target
    NOFAULT
    CASEND
    CASE                            ; 6
    jmp 0x40:target
    CASEND
    CASE                            ; 7
    push word 0x40
    push word target
    retf
    CASEND
    CASE                            ; 8
    mov ax, 0x18
    mov ds, ax
    NOFAULT
    CASEND
    mov ax, 0x20                    ; 9
    lldt ax
    CASE
    mov ax, 0x14
    mov ds, ax
    NOFAULT
    CASEND
    CASE                            ; 10
    mov ax, 0x0C
    mov ds, ax
    NOFAULT
    CASEND
    lgdt [gdtr2e]                   ; 11: GDT limit 2Eh
    CASE
    mov ax, 0x28
    mov es, ax
    NOFAULT
    CASEND
    lgdt [gdtr2f]                   ; 12: GDT limit 2Fh
    CASE
    mov ax, 0x28
    mov es, ax
    NOFAULT
    CASEND
    lgdt [gdtr]                     ; the GDT limit 37h again
    xor ax, ax                      ; 13
    lldt ax
    CASE
    mov ax, 0x04
    mov ds, ax
    NOFAULT
    CASEND
    CASE                            ; 14
    call 0x28:0x0100
    NOFAULT
    CASEND
    CASE                            ; 15
    jmp 0x28:0x0100
    CASEND
    CASE                            ; 16
    push word 0x28
    push word 0x0100
    retf
    CASEND
    CASE                            ; 17
    call 0x30:0
    NOFAULT
    CASEND
    CASE                            ; 18
    mov ax, 0x48
    lldt ax
    NOFAULT
    CASEND
    CASE                            ; 19
    int 0x20
    NOFAULT
    CASEND
    CASE                            ; 20
    int 0x1F
    NOFAULT
    CASEND

    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

; target: a far transfer that should not have landed comes here (CS 40h)
target:
    mov ax, 0x10
    mov ds, ax
    mov dx, DATA_PORT
    mov ax, 0x7A7A                  ; "landed"
    out dx, ax
    mov ax, cs
    out dx, ax
    xor ax, ax
    out dx, ax
    out dx, ax
    out dx, ax
    mov ax, 0x10
    mov ss, ax
    mov sp, STACK_TOP
    jmp 0x08:resume
resume:
    jmp [next]

; nofault: the case went through: four words 0, the bytes left on the stack, then on
nofault:
    pop bx                          ; its return address
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov dx, DATA_PORT
    xor ax, ax
    out dx, ax
    out dx, ax
    out dx, ax
    out dx, ax
    mov ax, STACK_TOP
    sub ax, sp
    out dx, ax
    mov ax, 0x10
    mov ss, ax
    mov sp, STACK_TOP
    jmp [next]

v06:push word 0                     ; no error code
    push word 6
    jmp fault
v10:push word 10
    jmp fault
v11:push word 11
    jmp fault
v12:push word 12
    jmp fault
v13:push word 13
    jmp fault
v20:push word 0                     ; INT 20h went through the gate beyond the IDT limit
    push word 0x20
    jmp fault
bad:push word 0
    push word 0xFF
fault:
    pop ax                          ; vector
    pop bx                          ; error code
    pop cx                          ; IP
    pop si                          ; CS
    pop di                          ; FLAGS: SP is back where the fault was taken
    mov bp, sp
    mov dx, 0x10
    mov ds, dx
    mov es, dx
    mov dx, DATA_PORT
    out dx, ax
    mov ax, bx
    out dx, ax
    mov ax, si
    out dx, ax
    mov ax, cx
    out dx, ax
    mov ax, STACK_TOP
    sub ax, bp
    out dx, ax
    mov ax, 0x10
    mov ss, ax
    mov sp, STACK_TOP
    jmp [next]

; rebase: CX descriptors from BX get the image base added to their base
rebase:
    mov eax, [imgbase]
.l: xor edx, edx
    mov dh, [bx + 7]
    mov dl, [bx + 4]
    shl edx, 16
    mov dx, [bx + 2]
    add edx, eax
    mov [bx + 2], dx
    shr edx, 16
    mov [bx + 4], dl
    mov [bx + 7], dh
    add bx, 8
    loop .l
    ret

align 4
imgbase:  dd 0
next:     dw 0
p38:      dw 0, 0x38
gdtr:     dw 0x37
          dd 0
gdtr2e:   dw 0x2E
          dd 0
gdtr2f:   dw 0x2F
          dd 0
idtr:     dw 0x20 * 8 - 1
          dd 0

align 8
gdt:      dq 0
          dw 0xFFFF, 0x0000                 ; 08h: 16-bit code, ring 0
          db 0x00, 0x9B, 0x00, 0x00
          dw 0xFFFF, 0x0000                 ; 10h: 16-bit data, ring 0
          db 0x00, 0x93, 0x00, 0x00
          dw 0xFFFF, 0x0000                 ; 18h: 16-bit data, ring 0 (the in-limit control)
          db 0x00, 0x93, 0x00, 0x00
          dw 0x000F, ldt                    ; 20h: the LDT, limit 0Fh (its third descriptor lies past it)
          db 0x00, 0x82, 0x00, 0x00
          dw 0x00FF, 0x1000                 ; 28h: 16-bit readable code, ring 0, base image + 1000h, limit 00FFh
          db 0x00, 0x9B, 0x00, 0x00
          dw target, 0x0040                 ; 30h: 16-bit call gate, DPL 0, to 40h:target (past the limit)
          db 0x00, 0x84, 0x00, 0x00
gdt_end:                                    ; the GDT limit (37h) ends here
          dw 0xFFFF, 0x0000                 ; 38h: past the limit: a valid 16-bit data descriptor
          db 0x00, 0x93, 0x00, 0x00
          dw 0xFFFF, 0x0000                 ; 40h: past the limit: a valid 16-bit code descriptor
          db 0x00, 0x9B, 0x00, 0x00
          dw 0x000F, ldt                    ; 48h: past the limit: a valid LDT descriptor
          db 0x00, 0x82, 0x00, 0x00
gdt_all_end:

align 8
ldt:      dw 0xFFFF, 0x0000                 ; 04h: 16-bit data, ring 0
          db 0x00, 0x93, 0x00, 0x00
          dw 0xFFFF, 0x0000                 ; 0Ch: 16-bit data, ring 0
          db 0x00, 0x93, 0x00, 0x00
          dw 0xFFFF, 0x0000                 ; 14h: past the LDT limit: a valid 16-bit data descriptor
          db 0x00, 0x93, 0x00, 0x00
ldt_all_end:

align 8
idt:      times NVEC * 8 db 0

; the landing pad of 28h:0100h (image + 1100h): a transfer there that the code-segment limit did not stop
          times 0x1100 - ($ - $$) db 0
pad28:    mov ax, 0x10
          mov ds, ax
          mov dx, DATA_PORT
          mov ax, 0x2828                    ; landed in 28h past its limit
          out dx, ax
          jmp 0x08:target
