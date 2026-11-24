; P2i Lab: loads of DS, ES, FS and GS in protected mode, every access byte.
;
; For each of the 256 access bytes of a descriptor (Present, DPL, S, type, Accessed set or
; clear) and each RPL of the selector, at CPL 0 and at CPL 3:
;   MOV ES,AX   POP DS   MOV FS,[mem]   LES SI,[mem]            (descriptor A, in the GDT)
;   MOV ES,AX on descriptor B (page granular), C (limit above 64 KB) and L (in the LDT).
; After the load, the very next instructions go through the loaded segment: a read at 0, a
; read at 00FFh, a read at 0100h and a write at 1 (their faults are part of the result: they
; show the base, the limit, the granularity and the type that reached the descriptor cache).
;
; Why: a 486 only writes a descriptor's Accessed bit when it is clear (the 386 always did),
; and the core now ends such a load without the microcode's tail. Run with and without
; +p2i_ldf_off (the 386 path): the words sent to port E4 must be the same.
;
; Port E4, four words per case:
;   0: vector of the load's fault (0: none) + 100h * the probes that faulted (bit 0 read at 0,
;      bit 1 read at 00FFh, bit 2 read at 0100h, bit 3 write, bit 4 the read at 0 again)
;   1: error code of the load's fault, xor the offset register of LES (1234h when it loads)
;   2: the segment register after the load
;   3: the byte read at 0 (FFh: not read) + 100h * the access byte after the load
; Status port E0 = 01 at the end, FF on an unexpected fault.
BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
RING0_SP    equ 0x1F00
RING3_SP    equ 0x1D00
SCRATCH_A   equ 0x2000              ; descriptors A, B, C
SCRATCH_L   equ 0x2400              ; descriptor L (LDT)

SEL_A equ 0x38
SEL_B equ 0x40
SEL_C equ 0x48
SEL_L equ 0x04                      ; LDT, index 0

; one pass: %1 kind (0 MOV ES,AX; 1 POP DS; 2 MOV FS,[m]; 3 LES SI,[m]), %2 selector,
; %3 address of the descriptor's access byte, %4 the good data selector of this ring
%macro PASS 4
    mov word [cnt], 0
%%case:
    mov ax, [cnt]
    mov dx, ax
    shr dx, 2
    mov [%3], dl                    ; the access byte, Accessed bit included
    and ax, 3
    or ax, %2
    mov [selw], ax
    mov word [flt_vec], 0
    mov word [flt_err], 0
    xor cx, cx                      ; CH: probes that faulted, CL: the probe in progress (0: the load)
    xor si, si
    mov dl, 0xFF
    mov bx, %4                      ; the target register starts from the good segment
%if %1 == 0 || %1 == 3
    mov es, bx
%elif %1 == 2
    mov fs, bx
%endif
    mov di, %%loaded
%if %1 == 0
    mov ax, [selw]
    mov es, ax
%elif %1 == 1
    push word [selw]
    pop ds
%elif %1 == 2
    mov fs, [selw]
%else
    les si, [fptr]
%endif
%%loaded:
    mov cl, 1
    mov di, %%p1
%if %1 == 0 || %1 == 3
    mov dl, [es:0]
%elif %1 == 1
    mov dl, [0]
%else
    mov dl, [fs:0]
%endif
%%p1:
    mov cl, 2
    mov di, %%p2
%if %1 == 0 || %1 == 3
    mov al, [es:0x00FF]
%elif %1 == 1
    mov al, [0x00FF]
%else
    mov al, [fs:0x00FF]
%endif
%%p2:
    mov cl, 4
    mov di, %%p3
%if %1 == 0 || %1 == 3
    mov al, [es:0x0100]
%elif %1 == 1
    mov al, [0x0100]
%else
    mov al, [fs:0x0100]
%endif
%%p3:
    mov cl, 8
    mov di, %%p4
%if %1 == 0 || %1 == 3
    mov [es:1], al
%elif %1 == 1
    mov [1], al
%else
    mov [fs:1], al
%endif
%%p4:
    mov cl, 0x10                    ; the read at 0 again, no longer right behind the load
    mov di, %%p5
%if %1 == 0 || %1 == 3
    mov ah, [es:0]                  ; (not AL: the moffs form takes another path)
%elif %1 == 1
    mov ah, [0]
%else
    mov ah, [fs:0]
%endif
%%p5:
%if %1 == 0 || %1 == 3
    mov bx, es
%elif %1 == 1
    mov bx, ds
    mov ax, %4
    mov ds, ax                      ; back to the good data segment
%else
    mov bx, fs
%endif
    mov ax, [flt_vec]
    or ah, ch
    out DATA_PORT, ax
    mov ax, [flt_err]
    xor ax, si
    out DATA_PORT, ax
    mov ax, bx
    out DATA_PORT, ax
    mov ah, [%3]
    mov al, dl
    out DATA_PORT, ax
    inc word [cnt]
    cmp word [cnt], 1024
    jb %%case
%endmacro

%macro PASSES 1                     ; %1: the good data selector of this ring
    PASS 0, SEL_A, gdt + SEL_A + 5, %1
    PASS 1, SEL_A, gdt + SEL_A + 5, %1
    PASS 2, SEL_A, gdt + SEL_A + 5, %1
    PASS 3, SEL_A, gdt + SEL_A + 5, %1
    PASS 0, SEL_B, gdt + SEL_B + 5, %1
    PASS 0, SEL_C, gdt + SEL_C + 5, %1
    PASS 0, SEL_L, ldt + 5, %1
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    xor eax, eax
    mov ax, cs
    shl eax, 4                      ; the linear address of this image
    mov bx, gdt + 8                 ; every descriptor's base is relative to the image
    mov cx, (gdt_end - gdt) / 8 - 1
rebase:
    call rebase1
    add bx, 8
    loop rebase
    mov bx, ldt
    call rebase1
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

rebase1:                            ; add EAX to the base of the descriptor at BX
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
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov esp, RING0_SP
    mov ax, 0x18
    ltr ax
    mov ax, 0x30
    lldt ax
    push word 0x3002                ; IOPL 3: ring 3 may use the data port
    popf
    mov word [fptr], 0x1234

    PASSES 0x10

    push word 0x2B                  ; to ring 3: SS, SP, CS, IP
    push word RING3_SP
    push word 0x23
    push word ring3
    retf
ring3:
    mov ax, 0x2B
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax

    PASSES 0x2B

    int 0x30

fin:                                ; INT 30h: the end
    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $
fail:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

; #NP, #SS, #GP: the load's fault is recorded (CL = 0), a probe's sets its bit in CH;
; the program resumes at DI. Only registers until DS is the ring-0 data segment.
%macro FAULT 1
    or ch, cl
    push bp
    mov bp, sp                      ; [bp+2] error code, [bp+4] IP
    push ax
    push ds
    mov ax, 0x10
    mov ds, ax
    test cl, cl
    jnz %%probe
    mov word [flt_vec], %1
    mov ax, [bp + 2]
    mov [flt_err], ax
%%probe:
    mov [bp + 4], di
    pop ds
    pop ax
    pop bp
    add sp, 2
    iret
%endmacro
h_np: FAULT 0x0B
h_ss: FAULT 0x0C
h_gp: FAULT 0x0D

align 4
gdtr:     dw gdt_end - gdt - 1
          dd gdt
idtr:     dw idt_end - idt - 1
          dd idt
cnt:      dw 0
flt_vec:  dw 0
flt_err:  dw 0
fptr:     dw 0x1234                 ; the far pointer of LES: offset, then the selector
selw:     dw 0

align 8
gdt:      dq 0
          dw 0xFFFF, 0x0000                 ; 08h: 16-bit code, ring 0
          db 0x00, 0x9B, 0x00, 0x00
          dw 0xFFFF, 0x0000                 ; 10h: 16-bit data, ring 0
          db 0x00, 0x93, 0x00, 0x00
          dw 0x0067, tss                    ; 18h: TSS (32-bit, available)
          db 0x00, 0x89, 0x00, 0x00
          dw 0xFFFF, 0x0000                 ; 20h: 16-bit code, ring 3
          db 0x00, 0xFB, 0x00, 0x00
          dw 0xFFFF, 0x0000                 ; 28h: 16-bit data, ring 3
          db 0x00, 0xF3, 0x00, 0x00
          dw 0x0007, ldt                    ; 30h: the LDT (one descriptor)
          db 0x00, 0x82, 0x00, 0x00
          dw 0x00FF, SCRATCH_A              ; 38h: A, 256 bytes; the access byte is set per case
          db 0x00, 0x00, 0x00, 0x00
          dw 0x0000, SCRATCH_A              ; 40h: B, one page (G = 1)
          db 0x00, 0x00, 0x80, 0x00
          dw 0x00FF, SCRATCH_A              ; 48h: C, 100FFh bytes (limit 19:16 = 1)
          db 0x00, 0x00, 0x01, 0x00
gdt_end:

align 8
ldt:      dw 0x00FF, SCRATCH_L              ; 04h: L, 256 bytes
          db 0x00, 0x00, 0x00, 0x00

align 8
idt:
%assign v 0
%rep 0x31
%if v == 0x0B
          dw h_np, 0x08
          db 0, 0x86
          dw 0
%elif v == 0x0C
          dw h_ss, 0x08
          db 0, 0x86
          dw 0
%elif v == 0x0D
          dw h_gp, 0x08
          db 0, 0x86
          dw 0
%elif v == 0x30
          dw fin, 0x08
          db 0, 0xE6                        ; reachable from ring 3
          dw 0
%else
          dw fail, 0x08
          db 0, 0x86
          dw 0
%endif
%assign v v + 1
%endrep
idt_end:

align 4
tss:      dd 0
          dd RING0_SP                       ; ESP0
          dw 0x10, 0                        ; SS0
          times 0x68 - 12 db 0

%if ($ - $$) > RING3_SP - 0x200
%error "the program reaches the stacks"
%endif
times SCRATCH_A - ($ - $$) db 0
    db 0x5A                                 ; read at 0 through A, B, C
    times 0xFF - 1 db 0x11
    db 0x22                                 ; at 00FFh
    db 0x33                                 ; at 0100h
times SCRATCH_L - ($ - $$) db 0
    db 0xA5                                 ; read at 0 through L
    times 0xFF - 1 db 0x44
    db 0x55
    db 0x66
times 0x3000 - ($ - $$) db 0
