; P2i Lab: far transfers in protected mode to a code or data descriptor of every type.
;
; For each access byte with S = 1 (Present, DPL, the eight code and eight data types,
; Accessed set or clear) and each RPL of the selector, from CPL 0 and from CPL 3:
;   JMP FAR [mem]   CALL FAR [mem] (then RETF back)   RETF   IRET   INT n (then IRET back)
; to the descriptor T of the GDT, whose base is the program's. A transfer that succeeds
; lands on "landed" (or on the routine it calls) and reports CS; every case then comes back
; to the pass's own ring through INT 31h.
;
; Why: a 486 only writes a descriptor's Accessed bit when it is clear, and the core now ends
; such a load without the microcode's write word. Run with and without +p2i_ldf_off (the
; 386 path): the words sent to port E4 must be the same.
;
; Port E4, three words per case:
;   0: vector of the fault (0: none) + 100h * the access byte after the transfer
;   1: error code of the fault
;   2: CS where the transfer landed (FFFFh: it did not land)
; Status port E0 = 01 at the end, FF on an unexpected fault.
BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
RING0_SP    equ 0x1F00
RING3_SP    equ 0x1D00
SEL_T       equ 0x38

%macro PASS 1                       ; %1 kind: 0 JMP FAR, 1 CALL FAR, 2 RETF, 3 IRET, 4 INT 40h
    mov word [cnt], 0
%%case:
    mov ax, [cnt]                   ; bits 1-0 RPL, 5-2 type, 8-6 Present and DPL
    mov dx, ax
    shr dx, 2
    mov dh, dl
    and dl, 0x0F
    shl dh, 1
    and dh, 0xE0
    or dl, dh
    or dl, 0x10                     ; S = 1
    mov [gdt + SEL_T + 5], dl
    and ax, 3
    or ax, SEL_T
    mov [fsel], ax
    mov [idt + 0x40 * 8 + 2], ax    ; the selector of the gate of INT 40h
    mov word [flt_vec], 0
    mov word [flt_err], 0
    mov bx, 0xFFFF
    mov di, %%after
%if %1 == 0
    mov word [fptr], landed
    jmp far [fptr]
%elif %1 == 1
    mov word [fptr], called
    call far [fptr]
%elif %1 == 2
    call ret_stack                  ; SS:SP for a return to an outer ring
    push word [fsel]
    push word landed
    retf
%elif %1 == 3
    call ret_stack
    pushf
    push word [fsel]
    push word landed
    iret
%else
    int 0x40
%endif
%%after:
    mov di, %%back
    int 0x31                        ; back to the pass's ring, its segments and its stack
%%back:
    mov ax, [flt_vec]
    mov ah, [gdt + SEL_T + 5]
    out DATA_PORT, ax
    mov ax, [flt_err]
    out DATA_PORT, ax
    mov ax, bx
    out DATA_PORT, ax
    inc word [cnt]
    cmp word [cnt], 512
    jb %%case
%endmacro

%macro PASSES 0
    PASS 0
    PASS 1
    PASS 2
    PASS 3
    PASS 4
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

pm: mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov esp, RING0_SP
    mov ax, 0x18
    ltr ax
    push word 0x3002                ; IOPL 3: ring 3 may use the data port
    popf

    mov word [ring_cs], 0x08
    mov word [ring_ds], 0x10
    mov word [ring_ss], 0x10
    mov word [ring_sp], RING0_SP
    PASSES

    mov word [ring_cs], 0x23
    mov word [ring_ds], 0x2B
    mov word [ring_ss], 0x2B
    mov word [ring_sp], RING3_SP
    mov di, ring3
    int 0x31                        ; to ring 3
ring3:
    PASSES

    int 0x30

; pushes the SS:SP a far return pops when it goes to an outer ring: the ring-3 stack for a
; selector of RPL 3, else the pass's own (the return then faults on SS, after CS is checked)
ret_stack:
    pop si                          ; the return address
    mov ax, [fsel]
    and ax, 3
    cmp ax, 3
    mov ax, [ring_ss]
    mov cx, [ring_sp]
    jne .own
    mov ax, 0x2B
    mov cx, RING3_SP
.own:
    push ax
    push cx
    jmp si

; where a transfer lands: CS is reported, then the case goes on (at DI, through INT 31h)
landed:
    mov bx, cs
    jmp di
called:                             ; the target of CALL FAR: reports CS and returns
    mov bx, cs
    retf
h40:                                ; the target of INT 40h
    mov bx, cs
    iret

; INT 31h: continue at DI in the pass's ring (ring_cs), with its data segments and its stack
h31:
    mov ax, 0x10
    mov ds, ax
    mov ss, ax
    mov sp, RING0_SP
    push word [ring_ss]
    push word [ring_sp]
    push word 0x3002
    push word [ring_cs]
    push di
    mov ax, [ring_ds]
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ds, ax
    iret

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

; #TS, #NP, #SS, #GP of a transfer: recorded, and the case goes on at DI through INT 31h's path
%macro FAULT 1
    mov ax, 0x10
    mov ds, ax
    mov bp, sp
    mov ax, [ss:bp]
    mov [flt_err], ax
    mov word [flt_vec], %1
    jmp h31
%endmacro
h_ts: FAULT 0x0A                    ; a gate to ring 1 or 2: no stack for them in the TSS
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
ring_cs:  dw 0
ring_ds:  dw 0
ring_ss:  dw 0
ring_sp:  dw 0
fptr:     dw 0                      ; the far pointer: offset, then the selector
fsel:     dw 0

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
          dq 0                              ; 30h
          dw 0xFFFF, 0x0000                 ; 38h: T, the program; the access byte is set per case
          db 0x00, 0x00, 0x00, 0x00
gdt_end:

align 8
idt:
%assign v 0
%rep 0x41
%if v == 0x0A
          dw h_ts, 0x08
          db 0, 0x86
          dw 0
%elif v == 0x0B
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
%elif v == 0x31
          dw h31, 0x08
          db 0, 0xE6
          dw 0
%elif v == 0x40
          dw h40, SEL_T                     ; its selector is set per case
          db 0, 0xE6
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
times 0x2000 - ($ - $$) db 0
