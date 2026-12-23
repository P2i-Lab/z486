; p2i_fartail: real mode, far transfers inside the limit: the instruction at the target uses the new CS at once (fartail). The words demanded are a
; real Intel processor's (i5, /dev/kvm).
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODE_BASE   equ 0x00010000
DATA        equ 0x00020000
PTAB        equ 0x00001000              ; the bench's page table (identity, 128 pages)
LDTB        equ 0x0002F000              ; one page; the next one (30000h) is not there
GDT2        equ 0x00031FF8              ; entry 0 at the end of a page that is not there, the others on the next one
RESUME      equ 0x00020400
FARP        equ 0x00020500
%macro DESC 4                   ; base, limit, access byte, flags nibble (G, D/B)
    dw (%2) & 0xFFFF
    dw (%1) & 0xFFFF
    db ((%1) >> 16) & 0xFF
    db %3
    db (((%2) >> 16) & 0x0F) | ((%4) << 4)
    db ((%1) >> 24) & 0xFF
%endmacro
%macro GATE 3                   ; selector, offset, access byte
    dw %2
    dw %1
    db 0
    db %3
    dw 0
%endmacro
align 8
gdt:
    dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, ring 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, ring 0
    DESC LDTB, 0xFFF, 0x82, 0x0             ; 18 LDT, one page
    DESC DATA, 0xFFFFF, 0x93, 0xC           ; 20 data, ring 0, another base
    dq 0                                    ; 28
    GATE 0x08, cgate, 0x8C                  ; 30 386 call gate, ring 0
    DESC DATA, 0xFFFFF, 0x92, 0xC           ; 38 data, not yet accessed
    DESC DATA, 0xFFFFF, 0x13, 0xC           ; 40 data, not present
    DESC DATA, 0xFFFFF, 0x99, 0xC           ; 48 code, execute only
gdt_end:
gdt_desc:
    dw gdt_end - gdt - 1
    dd CODE_BASE + gdt
gdt2_desc:
    dw gdt_end - gdt - 1
    dd GDT2
align 8
idt:
    times 6 dq 0
    GATE 0x08, ud_handler, 0x8E             ; 06 #UD
    times 4 dq 0
    GATE 0x08, np_handler, 0x8E             ; 0B #NP
    GATE 0x08, ss_handler, 0x8E             ; 0C #SS
    GATE 0x08, gp_handler, 0x8E             ; 0D #GP
    GATE 0x08, pf_handler, 0x8E             ; 0E #PF
    times (0x30 - 15) dq 0
    GATE 0x100C, cgate, 0x8E                ; 30 interrupt gate, its target past the LDT's limit
idt_end:
idt_desc:
    dw idt_end - idt - 1
    dd CODE_BASE + idt
cgate:
    iretd
ud_handler:
    push dword 0
    mov eax, 0xFA000006
    jmp short fault
np_handler:
    mov eax, 0xFA00000B
    jmp short fault
ss_handler:
    mov eax, 0xFA00000C
    jmp short fault
gp_handler:
    mov eax, 0xFA00000D
    jmp short fault
pf_handler:
    mov eax, 0xFA00000E
fault:
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    mov eax, cr2
    out DATA_PORT, eax
    mov esp, 0x38000
    jmp dword [ss:RESUME]
%assign CASE 0
%macro BEGIN 0
    %assign CASE CASE + 1
    mov eax, 0xCA000000 + CASE
    out DATA_PORT, eax
    xor eax, eax
    mov cr2, eax
%endmacro
%macro TRY 1+
    mov dword [ss:RESUME], %%next
    %1
%%next:
%endmacro
%macro OUTR 1
    mov eax, %1
    out DATA_PORT, eax
%endmacro
%macro DSDS 0
    mov ax, 0x10
    mov ds, ax
%endmacro
times 0x600 - ($ - $$) db 0x90
start:
    cli
    lgdt [cs:gdt_desc]
    lidt [cs:idt_desc]
    mov esp, 0x38000
    mov ax, 0x10
    mov ds, ax
    mov ss, ax
    mov ax, 0x18
    lldt ax
    mov edi, LDTB                           ; an LDT of null descriptors but the first one
    mov ecx, 1024
    xor eax, eax
    mov ax, 0x10
    mov es, ax
    xor eax, eax
    cld
    rep stosd
; REAL MODE: far transfers inside the limit (RETF, RETF n, IRET, far JMP and CALL, direct and through memory, with and without 66h): the instruction at the
; target uses the new CS at once
; port E4: CA0000nn, then vector << 16 | IP - 10h, CS << 16 | FLAGS of the frame, ESP (pushed frame's place + 6), SS << 16 | DS,
; the words at 2000:8000, 7FFC, 7FF8, 7FF4, 0810 and EAX
    mov dword [CODE_BASE + gdt + 0x28], 0x0000FFFF        ; 28: 16-bit code, this program
    mov dword [CODE_BASE + gdt + 0x2C], 0x00009B01
    mov dword [CODE_BASE + gdt + 0x40], 0x0000FFFF        ; 40: 16-bit data, limit FFFFh
    mov dword [CODE_BASE + gdt + 0x44], 0x00009300
    mov edi, 0x2E000
    xor ecx, ecx
.v: lea eax, [ecx * 4 + ecx + hhs - $$]
    or eax, 0x10000000
    stosd
    inc ecx
    cmp ecx, 0x100
    jb .v
    jmp 0x28:p16
BITS 16
p16:
    mov ax, 0x40
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    and eax, 0xFFFFFFFE
    mov cr0, eax
    jmp 0x1000:go
hhs:
%assign V 0
%rep 256
    db 0xE8
    dw hcom0 - ($ + 2)
    nop
    nop
%assign V V + 1
%endrep
idr: dw 0x3FF
    dd 0x2E000
vsp: dw 0
vst: dw 0
hcom0:
    mov [cs:sv], eax
    pop ax
    mov [cs:sv + 4], ds
    mov [cs:sv + 8], esp
    mov [cs:sv + 12], ss
    mov cx, 0x1000
    mov ds, cx
    sub ax, hhs + 3
    mov cl, 5
    div cl
    mov bp, sp
    movzx eax, al
    shl eax, 16
    mov ax, [bp]
    sub ax, 0x10
    out DATA_PORT, eax
    mov eax, [bp + 2]                       ; CS, FLAGS
    rol eax, 16
    out DATA_PORT, eax
    mov eax, [sv + 8]
    add eax, 6
    out DATA_PORT, eax
    mov ax, [sv + 12]
    shl eax, 16
    mov ax, [sv + 4]
    out DATA_PORT, eax
    mov ax, 0x2000
    mov es, ax
    mov eax, [es:0x8000]
    out DATA_PORT, eax
    mov eax, [es:0x7FFC]
    out DATA_PORT, eax
    mov eax, [es:0x7FF8]
    out DATA_PORT, eax
    mov eax, [es:0x7FF4]
    out DATA_PORT, eax
    mov eax, [es:0x0810]
    out DATA_PORT, eax
    mov eax, [sv]
    out DATA_PORT, eax
    mov ax, 0x1000
    mov ss, ax
    mov sp, [vsp]
    ret
sv: times 4 dd 0
%macro RC 4+                                ; flags, stack kind, target, the instruction (bytes)
    BEGIN
    push word .b%%x - .a%%x
    mov si, .a%%x
    mov dx, %1
    mov bx, %3 * 256 + %2
    jmp short .c%%x
.a%%x:
    %4
.b%%x:
.c%%x:
    pop cx
    call one
%endmacro
tcodes:
.t0: db 0x0E, 0xCC
    times 16 - ($ - .t0) db 0xCC
.t1: db 0x8C, 0xC8, 0xCC
    times 16 - ($ - .t1) db 0xCC
.t2: db 0x9A, 0x30, 0, 1, 0x2F
    times 16 - ($ - .t2) db 0xCC
.t3: db 0xCD, 0x40
    times 16 - ($ - .t3) db 0xCC
.t4: db 0x0F, 0x0B
    times 16 - ($ - .t4) db 0xCC
.t5: db 0x2E, 0xA0, 0x40, 0, 0xCC
    times 16 - ($ - .t5) db 0xCC
.t6: db 0x2E, 0xFF, 0x36, 0x40, 0, 0xCC
    times 16 - ($ - .t6) db 0xCC
.t7: db 0x2E, 0xFF, 0x2E, 0x42, 0
    times 16 - ($ - .t7) db 0xCC
.t8: db 0x66, 0x0E, 0xCC
    times 16 - ($ - .t8) db 0xCC
.t9: db 0x8C, 0x0E, 0x10, 0x08, 0xCC
    times 16 - ($ - .t9) db 0xCC
.t10: db 0xCC
    times 16 - ($ - .t10) db 0xCC
.t11: db 0xF6, 0xF4
    times 16 - ($ - .t11) db 0xCC
one:
    mov [vsp], sp
    mov ax, 0x3000
    mov es, ax
    mov di, 0x10
    cld
    rep movsb
    mov al, 0x90
    mov cx, 8
    rep stosb
    mov ax, 0x2000
    mov es, ax
    mov di, 0xF028                          ; the target: 2F01:0018
    movzx si, bh
    shl si, 4
    add si, tcodes
    mov cx, 16
    rep movsb
    mov al, 0xCC
    mov cx, 24
    rep stosb
    mov dword [es:0xF050], 0x0060E75A       ; 2F01:0040: a byte, 2F01:0042: the pointer 3000:0060
    mov word [es:0xF054], 0x3000
    push es
    mov ax, 0x3000
    mov es, ax
    mov dword [es:0x40], 0x0070E7A5         ; the former segment's
    mov word [es:0x44], 0x3000
    mov dword [es:0x60], 0xCCCCCCCC
    mov dword [es:0x70], 0xCC909090
    pop es
    mov dword [es:0x7FF4], 0x5A5A5A5A
    mov dword [es:0x7FF8], 0x5B5B5B5B
    mov dword [es:0x7FFC], 0x5C5C5C5C
    mov dword [es:0x8000], 0x00000018
    mov dword [es:0x8004], 0x20002F01
    mov word [es:0x8008], dx
    mov word [es:0x800A], 0
    or bl, bl
    jz .s
    mov dword [es:0x8000], 0x2F010018
    mov word [es:0x8004], dx
.s: mov dword [es:0x800C], 0x5D5D5D5D
    mov dword [es:0x810], 0x11111111
    mov dword [es:0x820], 0x00000018
    mov dword [es:0x824], 0x00002F01
    mov dword [es:0x830], 0x2F010018
    mov dword [es:0x7FFA], 0x30000010
    mov [es:0x7FFE], dx
    mov eax, 0x00010018
    mov fs, [cs:seg2]
    mov gs, [cs:seg2]
    mov ds, [cs:seg2]
    mov ss, [cs:seg2]
    mov esp, 0x7FFA
    iret
seg2: dw 0x2000
go:
    mov ax, 0x1000
    mov ds, ax
    mov ss, ax
    mov esp, 0xF000
    lidt [idr]
    RC 0x2, 0, 0, db 0x66, 0xCB   ; 66h RETF; PUSH CS
    RC 0x2, 0, 1, db 0x66, 0xCB   ; 66h RETF; MOV AX,CS
    RC 0x2, 0, 2, db 0x66, 0xCB   ; 66h RETF; CALL FAR
    RC 0x2, 0, 3, db 0x66, 0xCB   ; 66h RETF; INT 40h
    RC 0x2, 0, 4, db 0x66, 0xCB   ; 66h RETF; UD2
    RC 0x2, 0, 5, db 0x66, 0xCB   ; 66h RETF; MOV AL,CS:[40h]
    RC 0x2, 0, 6, db 0x66, 0xCB   ; 66h RETF; PUSH CS:[40h]
    RC 0x2, 0, 7, db 0x66, 0xCB   ; 66h RETF; JMP FAR CS:[42h]
    RC 0x2, 0, 8, db 0x66, 0xCB   ; 66h RETF; 66h PUSH CS
    RC 0x2, 0, 9, db 0x66, 0xCB   ; 66h RETF; MOV [m],CS
    RC 0x2, 0, 10, db 0x66, 0xCB   ; 66h RETF; INT3
    RC 0x2, 0, 11, db 0x66, 0xCB   ; 66h RETF; DIV by 0
    RC 0x2, 1, 0, db 0xCB   ; RETF; PUSH CS
    RC 0x2, 1, 1, db 0xCB   ; RETF; MOV AX,CS
    RC 0x2, 1, 2, db 0xCB   ; RETF; CALL FAR
    RC 0x2, 1, 3, db 0xCB   ; RETF; INT 40h
    RC 0x2, 1, 4, db 0xCB   ; RETF; UD2
    RC 0x2, 1, 5, db 0xCB   ; RETF; MOV AL,CS:[40h]
    RC 0x2, 1, 6, db 0xCB   ; RETF; PUSH CS:[40h]
    RC 0x2, 1, 7, db 0xCB   ; RETF; JMP FAR CS:[42h]
    RC 0x2, 1, 8, db 0xCB   ; RETF; 66h PUSH CS
    RC 0x2, 1, 9, db 0xCB   ; RETF; MOV [m],CS
    RC 0x2, 1, 10, db 0xCB   ; RETF; INT3
    RC 0x2, 1, 11, db 0xCB   ; RETF; DIV by 0
    RC 0x2, 0, 0, db 0x66, 0xCA, 8, 0   ; 66h RETF 8; PUSH CS
    RC 0x2, 0, 1, db 0x66, 0xCA, 8, 0   ; 66h RETF 8; MOV AX,CS
    RC 0x2, 0, 2, db 0x66, 0xCA, 8, 0   ; 66h RETF 8; CALL FAR
    RC 0x2, 0, 3, db 0x66, 0xCA, 8, 0   ; 66h RETF 8; INT 40h
    RC 0x2, 0, 4, db 0x66, 0xCA, 8, 0   ; 66h RETF 8; UD2
    RC 0x2, 0, 5, db 0x66, 0xCA, 8, 0   ; 66h RETF 8; MOV AL,CS:[40h]
    RC 0x2, 0, 6, db 0x66, 0xCA, 8, 0   ; 66h RETF 8; PUSH CS:[40h]
    RC 0x2, 0, 7, db 0x66, 0xCA, 8, 0   ; 66h RETF 8; JMP FAR CS:[42h]
    RC 0x2, 0, 8, db 0x66, 0xCA, 8, 0   ; 66h RETF 8; 66h PUSH CS
    RC 0x2, 0, 9, db 0x66, 0xCA, 8, 0   ; 66h RETF 8; MOV [m],CS
    RC 0x2, 0, 10, db 0x66, 0xCA, 8, 0   ; 66h RETF 8; INT3
    RC 0x2, 0, 11, db 0x66, 0xCA, 8, 0   ; 66h RETF 8; DIV by 0
    RC 0x2, 1, 0, db 0xCA, 8, 0   ; RETF 8; PUSH CS
    RC 0x2, 1, 1, db 0xCA, 8, 0   ; RETF 8; MOV AX,CS
    RC 0x2, 1, 2, db 0xCA, 8, 0   ; RETF 8; CALL FAR
    RC 0x2, 1, 3, db 0xCA, 8, 0   ; RETF 8; INT 40h
    RC 0x2, 1, 4, db 0xCA, 8, 0   ; RETF 8; UD2
    RC 0x2, 1, 5, db 0xCA, 8, 0   ; RETF 8; MOV AL,CS:[40h]
    RC 0x2, 1, 6, db 0xCA, 8, 0   ; RETF 8; PUSH CS:[40h]
    RC 0x2, 1, 7, db 0xCA, 8, 0   ; RETF 8; JMP FAR CS:[42h]
    RC 0x2, 1, 8, db 0xCA, 8, 0   ; RETF 8; 66h PUSH CS
    RC 0x2, 1, 9, db 0xCA, 8, 0   ; RETF 8; MOV [m],CS
    RC 0x2, 1, 10, db 0xCA, 8, 0   ; RETF 8; INT3
    RC 0x2, 1, 11, db 0xCA, 8, 0   ; RETF 8; DIV by 0
    RC 0x2, 0, 0, db 0x66, 0xCF   ; 66h IRET; PUSH CS
    RC 0x2, 0, 1, db 0x66, 0xCF   ; 66h IRET; MOV AX,CS
    RC 0x2, 0, 2, db 0x66, 0xCF   ; 66h IRET; CALL FAR
    RC 0x2, 0, 3, db 0x66, 0xCF   ; 66h IRET; INT 40h
    RC 0x2, 0, 4, db 0x66, 0xCF   ; 66h IRET; UD2
    RC 0x2, 0, 5, db 0x66, 0xCF   ; 66h IRET; MOV AL,CS:[40h]
    RC 0x2, 0, 6, db 0x66, 0xCF   ; 66h IRET; PUSH CS:[40h]
    RC 0x2, 0, 7, db 0x66, 0xCF   ; 66h IRET; JMP FAR CS:[42h]
    RC 0x2, 0, 8, db 0x66, 0xCF   ; 66h IRET; 66h PUSH CS
    RC 0x2, 0, 9, db 0x66, 0xCF   ; 66h IRET; MOV [m],CS
    RC 0x2, 0, 10, db 0x66, 0xCF   ; 66h IRET; INT3
    RC 0x2, 0, 11, db 0x66, 0xCF   ; 66h IRET; DIV by 0
    RC 0x2, 1, 0, db 0xCF   ; IRET; PUSH CS
    RC 0x2, 1, 1, db 0xCF   ; IRET; MOV AX,CS
    RC 0x2, 1, 2, db 0xCF   ; IRET; CALL FAR
    RC 0x2, 1, 3, db 0xCF   ; IRET; INT 40h
    RC 0x2, 1, 4, db 0xCF   ; IRET; UD2
    RC 0x2, 1, 5, db 0xCF   ; IRET; MOV AL,CS:[40h]
    RC 0x2, 1, 6, db 0xCF   ; IRET; PUSH CS:[40h]
    RC 0x2, 1, 7, db 0xCF   ; IRET; JMP FAR CS:[42h]
    RC 0x2, 1, 8, db 0xCF   ; IRET; 66h PUSH CS
    RC 0x2, 1, 9, db 0xCF   ; IRET; MOV [m],CS
    RC 0x2, 1, 10, db 0xCF   ; IRET; INT3
    RC 0x2, 1, 11, db 0xCF   ; IRET; DIV by 0
    RC 0x2, 0, 0, db 0x66, 0xEA, 0x18, 0, 0, 0, 1, 0x2F   ; 66h JMP FAR; PUSH CS
    RC 0x2, 0, 1, db 0x66, 0xEA, 0x18, 0, 0, 0, 1, 0x2F   ; 66h JMP FAR; MOV AX,CS
    RC 0x2, 0, 2, db 0x66, 0xEA, 0x18, 0, 0, 0, 1, 0x2F   ; 66h JMP FAR; CALL FAR
    RC 0x2, 0, 3, db 0x66, 0xEA, 0x18, 0, 0, 0, 1, 0x2F   ; 66h JMP FAR; INT 40h
    RC 0x2, 0, 4, db 0x66, 0xEA, 0x18, 0, 0, 0, 1, 0x2F   ; 66h JMP FAR; UD2
    RC 0x2, 0, 5, db 0x66, 0xEA, 0x18, 0, 0, 0, 1, 0x2F   ; 66h JMP FAR; MOV AL,CS:[40h]
    RC 0x2, 0, 6, db 0x66, 0xEA, 0x18, 0, 0, 0, 1, 0x2F   ; 66h JMP FAR; PUSH CS:[40h]
    RC 0x2, 0, 7, db 0x66, 0xEA, 0x18, 0, 0, 0, 1, 0x2F   ; 66h JMP FAR; JMP FAR CS:[42h]
    RC 0x2, 0, 8, db 0x66, 0xEA, 0x18, 0, 0, 0, 1, 0x2F   ; 66h JMP FAR; 66h PUSH CS
    RC 0x2, 0, 9, db 0x66, 0xEA, 0x18, 0, 0, 0, 1, 0x2F   ; 66h JMP FAR; MOV [m],CS
    RC 0x2, 0, 10, db 0x66, 0xEA, 0x18, 0, 0, 0, 1, 0x2F   ; 66h JMP FAR; INT3
    RC 0x2, 0, 11, db 0x66, 0xEA, 0x18, 0, 0, 0, 1, 0x2F   ; 66h JMP FAR; DIV by 0
    RC 0x2, 0, 0, db 0xEA, 0x18, 0, 1, 0x2F   ; JMP FAR; PUSH CS
    RC 0x2, 0, 1, db 0xEA, 0x18, 0, 1, 0x2F   ; JMP FAR; MOV AX,CS
    RC 0x2, 0, 2, db 0xEA, 0x18, 0, 1, 0x2F   ; JMP FAR; CALL FAR
    RC 0x2, 0, 3, db 0xEA, 0x18, 0, 1, 0x2F   ; JMP FAR; INT 40h
    RC 0x2, 0, 4, db 0xEA, 0x18, 0, 1, 0x2F   ; JMP FAR; UD2
    RC 0x2, 0, 5, db 0xEA, 0x18, 0, 1, 0x2F   ; JMP FAR; MOV AL,CS:[40h]
    RC 0x2, 0, 6, db 0xEA, 0x18, 0, 1, 0x2F   ; JMP FAR; PUSH CS:[40h]
    RC 0x2, 0, 7, db 0xEA, 0x18, 0, 1, 0x2F   ; JMP FAR; JMP FAR CS:[42h]
    RC 0x2, 0, 8, db 0xEA, 0x18, 0, 1, 0x2F   ; JMP FAR; 66h PUSH CS
    RC 0x2, 0, 9, db 0xEA, 0x18, 0, 1, 0x2F   ; JMP FAR; MOV [m],CS
    RC 0x2, 0, 10, db 0xEA, 0x18, 0, 1, 0x2F   ; JMP FAR; INT3
    RC 0x2, 0, 11, db 0xEA, 0x18, 0, 1, 0x2F   ; JMP FAR; DIV by 0
    RC 0x2, 0, 0, db 0x66, 0x9A, 0x18, 0, 0, 0, 1, 0x2F   ; 66h CALL FAR; PUSH CS
    RC 0x2, 0, 1, db 0x66, 0x9A, 0x18, 0, 0, 0, 1, 0x2F   ; 66h CALL FAR; MOV AX,CS
    RC 0x2, 0, 2, db 0x66, 0x9A, 0x18, 0, 0, 0, 1, 0x2F   ; 66h CALL FAR; CALL FAR
    RC 0x2, 0, 3, db 0x66, 0x9A, 0x18, 0, 0, 0, 1, 0x2F   ; 66h CALL FAR; INT 40h
    RC 0x2, 0, 4, db 0x66, 0x9A, 0x18, 0, 0, 0, 1, 0x2F   ; 66h CALL FAR; UD2
    RC 0x2, 0, 5, db 0x66, 0x9A, 0x18, 0, 0, 0, 1, 0x2F   ; 66h CALL FAR; MOV AL,CS:[40h]
    RC 0x2, 0, 6, db 0x66, 0x9A, 0x18, 0, 0, 0, 1, 0x2F   ; 66h CALL FAR; PUSH CS:[40h]
    RC 0x2, 0, 7, db 0x66, 0x9A, 0x18, 0, 0, 0, 1, 0x2F   ; 66h CALL FAR; JMP FAR CS:[42h]
    RC 0x2, 0, 8, db 0x66, 0x9A, 0x18, 0, 0, 0, 1, 0x2F   ; 66h CALL FAR; 66h PUSH CS
    RC 0x2, 0, 9, db 0x66, 0x9A, 0x18, 0, 0, 0, 1, 0x2F   ; 66h CALL FAR; MOV [m],CS
    RC 0x2, 0, 10, db 0x66, 0x9A, 0x18, 0, 0, 0, 1, 0x2F   ; 66h CALL FAR; INT3
    RC 0x2, 0, 11, db 0x66, 0x9A, 0x18, 0, 0, 0, 1, 0x2F   ; 66h CALL FAR; DIV by 0
    RC 0x2, 0, 0, db 0x9A, 0x18, 0, 1, 0x2F   ; CALL FAR; PUSH CS
    RC 0x2, 0, 1, db 0x9A, 0x18, 0, 1, 0x2F   ; CALL FAR; MOV AX,CS
    RC 0x2, 0, 2, db 0x9A, 0x18, 0, 1, 0x2F   ; CALL FAR; CALL FAR
    RC 0x2, 0, 3, db 0x9A, 0x18, 0, 1, 0x2F   ; CALL FAR; INT 40h
    RC 0x2, 0, 4, db 0x9A, 0x18, 0, 1, 0x2F   ; CALL FAR; UD2
    RC 0x2, 0, 5, db 0x9A, 0x18, 0, 1, 0x2F   ; CALL FAR; MOV AL,CS:[40h]
    RC 0x2, 0, 6, db 0x9A, 0x18, 0, 1, 0x2F   ; CALL FAR; PUSH CS:[40h]
    RC 0x2, 0, 7, db 0x9A, 0x18, 0, 1, 0x2F   ; CALL FAR; JMP FAR CS:[42h]
    RC 0x2, 0, 8, db 0x9A, 0x18, 0, 1, 0x2F   ; CALL FAR; 66h PUSH CS
    RC 0x2, 0, 9, db 0x9A, 0x18, 0, 1, 0x2F   ; CALL FAR; MOV [m],CS
    RC 0x2, 0, 10, db 0x9A, 0x18, 0, 1, 0x2F   ; CALL FAR; INT3
    RC 0x2, 0, 11, db 0x9A, 0x18, 0, 1, 0x2F   ; CALL FAR; DIV by 0
    RC 0x2, 0, 0, db 0x66, 0xFF, 0x2E, 0x20, 0x08   ; 66h JMP FAR [m]; PUSH CS
    RC 0x2, 0, 1, db 0x66, 0xFF, 0x2E, 0x20, 0x08   ; 66h JMP FAR [m]; MOV AX,CS
    RC 0x2, 0, 2, db 0x66, 0xFF, 0x2E, 0x20, 0x08   ; 66h JMP FAR [m]; CALL FAR
    RC 0x2, 0, 3, db 0x66, 0xFF, 0x2E, 0x20, 0x08   ; 66h JMP FAR [m]; INT 40h
    RC 0x2, 0, 4, db 0x66, 0xFF, 0x2E, 0x20, 0x08   ; 66h JMP FAR [m]; UD2
    RC 0x2, 0, 5, db 0x66, 0xFF, 0x2E, 0x20, 0x08   ; 66h JMP FAR [m]; MOV AL,CS:[40h]
    RC 0x2, 0, 6, db 0x66, 0xFF, 0x2E, 0x20, 0x08   ; 66h JMP FAR [m]; PUSH CS:[40h]
    RC 0x2, 0, 7, db 0x66, 0xFF, 0x2E, 0x20, 0x08   ; 66h JMP FAR [m]; JMP FAR CS:[42h]
    RC 0x2, 0, 8, db 0x66, 0xFF, 0x2E, 0x20, 0x08   ; 66h JMP FAR [m]; 66h PUSH CS
    RC 0x2, 0, 9, db 0x66, 0xFF, 0x2E, 0x20, 0x08   ; 66h JMP FAR [m]; MOV [m],CS
    RC 0x2, 0, 10, db 0x66, 0xFF, 0x2E, 0x20, 0x08   ; 66h JMP FAR [m]; INT3
    RC 0x2, 0, 11, db 0x66, 0xFF, 0x2E, 0x20, 0x08   ; 66h JMP FAR [m]; DIV by 0
    RC 0x2, 0, 0, db 0xFF, 0x2E, 0x30, 0x08   ; JMP FAR [m]; PUSH CS
    RC 0x2, 0, 1, db 0xFF, 0x2E, 0x30, 0x08   ; JMP FAR [m]; MOV AX,CS
    RC 0x2, 0, 2, db 0xFF, 0x2E, 0x30, 0x08   ; JMP FAR [m]; CALL FAR
    RC 0x2, 0, 3, db 0xFF, 0x2E, 0x30, 0x08   ; JMP FAR [m]; INT 40h
    RC 0x2, 0, 4, db 0xFF, 0x2E, 0x30, 0x08   ; JMP FAR [m]; UD2
    RC 0x2, 0, 5, db 0xFF, 0x2E, 0x30, 0x08   ; JMP FAR [m]; MOV AL,CS:[40h]
    RC 0x2, 0, 6, db 0xFF, 0x2E, 0x30, 0x08   ; JMP FAR [m]; PUSH CS:[40h]
    RC 0x2, 0, 7, db 0xFF, 0x2E, 0x30, 0x08   ; JMP FAR [m]; JMP FAR CS:[42h]
    RC 0x2, 0, 8, db 0xFF, 0x2E, 0x30, 0x08   ; JMP FAR [m]; 66h PUSH CS
    RC 0x2, 0, 9, db 0xFF, 0x2E, 0x30, 0x08   ; JMP FAR [m]; MOV [m],CS
    RC 0x2, 0, 10, db 0xFF, 0x2E, 0x30, 0x08   ; JMP FAR [m]; INT3
    RC 0x2, 0, 11, db 0xFF, 0x2E, 0x30, 0x08   ; JMP FAR [m]; DIV by 0
    RC 0x2, 0, 0, db 0x66, 0xFF, 0x1E, 0x20, 0x08   ; 66h CALL FAR [m]; PUSH CS
    RC 0x2, 0, 1, db 0x66, 0xFF, 0x1E, 0x20, 0x08   ; 66h CALL FAR [m]; MOV AX,CS
    RC 0x2, 0, 2, db 0x66, 0xFF, 0x1E, 0x20, 0x08   ; 66h CALL FAR [m]; CALL FAR
    RC 0x2, 0, 3, db 0x66, 0xFF, 0x1E, 0x20, 0x08   ; 66h CALL FAR [m]; INT 40h
    RC 0x2, 0, 4, db 0x66, 0xFF, 0x1E, 0x20, 0x08   ; 66h CALL FAR [m]; UD2
    RC 0x2, 0, 5, db 0x66, 0xFF, 0x1E, 0x20, 0x08   ; 66h CALL FAR [m]; MOV AL,CS:[40h]
    RC 0x2, 0, 6, db 0x66, 0xFF, 0x1E, 0x20, 0x08   ; 66h CALL FAR [m]; PUSH CS:[40h]
    RC 0x2, 0, 7, db 0x66, 0xFF, 0x1E, 0x20, 0x08   ; 66h CALL FAR [m]; JMP FAR CS:[42h]
    RC 0x2, 0, 8, db 0x66, 0xFF, 0x1E, 0x20, 0x08   ; 66h CALL FAR [m]; 66h PUSH CS
    RC 0x2, 0, 9, db 0x66, 0xFF, 0x1E, 0x20, 0x08   ; 66h CALL FAR [m]; MOV [m],CS
    RC 0x2, 0, 10, db 0x66, 0xFF, 0x1E, 0x20, 0x08   ; 66h CALL FAR [m]; INT3
    RC 0x2, 0, 11, db 0x66, 0xFF, 0x1E, 0x20, 0x08   ; 66h CALL FAR [m]; DIV by 0
    RC 0x2, 0, 0, db 0xFF, 0x1E, 0x30, 0x08   ; CALL FAR [m]; PUSH CS
    RC 0x2, 0, 1, db 0xFF, 0x1E, 0x30, 0x08   ; CALL FAR [m]; MOV AX,CS
    RC 0x2, 0, 2, db 0xFF, 0x1E, 0x30, 0x08   ; CALL FAR [m]; CALL FAR
    RC 0x2, 0, 3, db 0xFF, 0x1E, 0x30, 0x08   ; CALL FAR [m]; INT 40h
    RC 0x2, 0, 4, db 0xFF, 0x1E, 0x30, 0x08   ; CALL FAR [m]; UD2
    RC 0x2, 0, 5, db 0xFF, 0x1E, 0x30, 0x08   ; CALL FAR [m]; MOV AL,CS:[40h]
    RC 0x2, 0, 6, db 0xFF, 0x1E, 0x30, 0x08   ; CALL FAR [m]; PUSH CS:[40h]
    RC 0x2, 0, 7, db 0xFF, 0x1E, 0x30, 0x08   ; CALL FAR [m]; JMP FAR CS:[42h]
    RC 0x2, 0, 8, db 0xFF, 0x1E, 0x30, 0x08   ; CALL FAR [m]; 66h PUSH CS
    RC 0x2, 0, 9, db 0xFF, 0x1E, 0x30, 0x08   ; CALL FAR [m]; MOV [m],CS
    RC 0x2, 0, 10, db 0xFF, 0x1E, 0x30, 0x08   ; CALL FAR [m]; INT3
    RC 0x2, 0, 11, db 0xFF, 0x1E, 0x30, 0x08   ; CALL FAR [m]; DIV by 0
    RC 0x102, 0, 0, db 0x66, 0xCB   ; 66h RETF; PUSH CS
    RC 0x102, 0, 4, db 0x66, 0xCB   ; 66h RETF; UD2
    RC 0x102, 0, 10, db 0x66, 0xCB   ; 66h RETF; INT3
    RC 0x102, 1, 0, db 0xCB   ; RETF; PUSH CS
    RC 0x102, 1, 4, db 0xCB   ; RETF; UD2
    RC 0x102, 1, 10, db 0xCB   ; RETF; INT3
    RC 0x102, 0, 0, db 0x66, 0xCA, 8, 0   ; 66h RETF 8; PUSH CS
    RC 0x102, 0, 4, db 0x66, 0xCA, 8, 0   ; 66h RETF 8; UD2
    RC 0x102, 0, 10, db 0x66, 0xCA, 8, 0   ; 66h RETF 8; INT3
    RC 0x102, 1, 0, db 0xCA, 8, 0   ; RETF 8; PUSH CS
    RC 0x102, 1, 4, db 0xCA, 8, 0   ; RETF 8; UD2
    RC 0x102, 1, 10, db 0xCA, 8, 0   ; RETF 8; INT3
    RC 0x102, 0, 0, db 0x66, 0xCF   ; 66h IRET; PUSH CS
    RC 0x102, 0, 4, db 0x66, 0xCF   ; 66h IRET; UD2
    RC 0x102, 0, 10, db 0x66, 0xCF   ; 66h IRET; INT3
    RC 0x102, 1, 0, db 0xCF   ; IRET; PUSH CS
    RC 0x102, 1, 4, db 0xCF   ; IRET; UD2
    RC 0x102, 1, 10, db 0xCF   ; IRET; INT3
    RC 0x102, 0, 0, db 0x66, 0xEA, 0x18, 0, 0, 0, 1, 0x2F   ; 66h JMP FAR; PUSH CS
    RC 0x102, 0, 4, db 0x66, 0xEA, 0x18, 0, 0, 0, 1, 0x2F   ; 66h JMP FAR; UD2
    RC 0x102, 0, 10, db 0x66, 0xEA, 0x18, 0, 0, 0, 1, 0x2F   ; 66h JMP FAR; INT3
    RC 0x102, 0, 0, db 0xEA, 0x18, 0, 1, 0x2F   ; JMP FAR; PUSH CS
    RC 0x102, 0, 4, db 0xEA, 0x18, 0, 1, 0x2F   ; JMP FAR; UD2
    RC 0x102, 0, 10, db 0xEA, 0x18, 0, 1, 0x2F   ; JMP FAR; INT3
    RC 0x102, 0, 0, db 0x66, 0x9A, 0x18, 0, 0, 0, 1, 0x2F   ; 66h CALL FAR; PUSH CS
    RC 0x102, 0, 4, db 0x66, 0x9A, 0x18, 0, 0, 0, 1, 0x2F   ; 66h CALL FAR; UD2
    RC 0x102, 0, 10, db 0x66, 0x9A, 0x18, 0, 0, 0, 1, 0x2F   ; 66h CALL FAR; INT3
    RC 0x102, 0, 0, db 0x9A, 0x18, 0, 1, 0x2F   ; CALL FAR; PUSH CS
    RC 0x102, 0, 4, db 0x9A, 0x18, 0, 1, 0x2F   ; CALL FAR; UD2
    RC 0x102, 0, 10, db 0x9A, 0x18, 0, 1, 0x2F   ; CALL FAR; INT3
    RC 0x102, 0, 0, db 0x66, 0xFF, 0x2E, 0x20, 0x08   ; 66h JMP FAR [m]; PUSH CS
    RC 0x102, 0, 4, db 0x66, 0xFF, 0x2E, 0x20, 0x08   ; 66h JMP FAR [m]; UD2
    RC 0x102, 0, 10, db 0x66, 0xFF, 0x2E, 0x20, 0x08   ; 66h JMP FAR [m]; INT3
    RC 0x102, 0, 0, db 0xFF, 0x2E, 0x30, 0x08   ; JMP FAR [m]; PUSH CS
    RC 0x102, 0, 4, db 0xFF, 0x2E, 0x30, 0x08   ; JMP FAR [m]; UD2
    RC 0x102, 0, 10, db 0xFF, 0x2E, 0x30, 0x08   ; JMP FAR [m]; INT3
    RC 0x102, 0, 0, db 0x66, 0xFF, 0x1E, 0x20, 0x08   ; 66h CALL FAR [m]; PUSH CS
    RC 0x102, 0, 4, db 0x66, 0xFF, 0x1E, 0x20, 0x08   ; 66h CALL FAR [m]; UD2
    RC 0x102, 0, 10, db 0x66, 0xFF, 0x1E, 0x20, 0x08   ; 66h CALL FAR [m]; INT3
    RC 0x102, 0, 0, db 0xFF, 0x1E, 0x30, 0x08   ; CALL FAR [m]; PUSH CS
    RC 0x102, 0, 4, db 0xFF, 0x1E, 0x30, 0x08   ; CALL FAR [m]; UD2
    RC 0x102, 0, 10, db 0xFF, 0x1E, 0x30, 0x08   ; CALL FAR [m]; INT3
BITS 32

    mov al, 1
    out STATUS_PORT, al
    hlt
