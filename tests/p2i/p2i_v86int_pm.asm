; P2i Lab (r1 v86int, TAG V86INT, study ip-1): software INT n, INT 3 and INTO in protected mode
; whose gate check fails: a gate of DPL < CPL (ring 3), or an IDT entry that is not a gate (any
; ring). Both raise #GP(vector*8+2) through the changed core's private prologue (ucode AA0-AB7).
; Run on base7 and on the changed core at the Fast, DX2-66 and DX-33 settings: the words sent to
; port E4 must be the same (tests/p2i/e4_diff.sh); every frame is also checked here (status FF on
; the first difference). At Fast the changed core must take about 22 core cycles less for each of
; the 351 #GP cases: about 7700 cycles less in "Total cycles".
;
; Part 1, ring 3, USE16: INT n for the 256 vectors through DPL-0 386 interrupt gates.
; Part 2, ring 3, USE32: INT 00h, 0Dh, 21h, 80h, FFh, INT 3 (CC), CD 03, INTO (CE) with OF = 1.
; Part 3, ring 0, USE16: INT 50h-57h, whose IDT entries are not gates: type 0, a data segment, a
;         code segment, an available 386 TSS, an LDT, a 386 call gate, a 286 call gate, a
;         not-present type 8 (the type is checked before P). #GP without a stack switch.
; Part 4, ring 3, USE16: the same eight entries, with the stack switch.
; Part 5, ring 3: gate 13 a 386 trap gate (IF stays set in the handler): INT 21h, INT 00h, CC.
; Part 6, ring 3: gate 13 a 286 interrupt gate (16-bit frame): INT 21h, INT 80h, CC, CE (OF = 1).
; Part 7, ring 3: 64 x INT 21h.
; The #GP handler checks the error code, EIP (the instruction), CS, EFLAGS (the flags PUSHFD read
; before the instruction, with RF), ESP and SS (ring 3), its own SP and SS, sends 8 words (0D00h +
; part, error code, EIP, EFLAGS low, EFLAGS high, handler SP, DS on entry, handler FLAGS; the 286
; gate's handler: 2D00h + part, error code, IP, FLAGS, 0, SP, DS, FLAGS), and returns past the
; instruction with RF cleared. A HLT at ring 3 (#GP(0) on a F4 byte) ends a part.
; A failed check sends FAxxh (xx = check), the value (two words), the part and the expected EIP,
; then FF to port E0. At the end 600Dh goes to port E4 and 01 to port E0.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

SEL_CODE0   equ 0x08            ; ring-0 USE16 code, base 10000h
SEL_DATA0   equ 0x10            ; ring-0 data, base 10000h
SEL_STACK0  equ 0x18            ; ring-0 stack, base 30000h
SEL_TSS     equ 0x20            ; 386 TSS
SEL_CODE3   equ 0x2B            ; ring-3 USE16 code, base 10000h
SEL_CODE3_32 equ 0x33           ; ring-3 USE32 code, base 10000h
SEL_DATA3   equ 0x3B            ; ring-3 data, base 10000h
SEL_STACK3  equ 0x43            ; ring-3 stack, base 40000h
STACK0_TOP  equ 0xF000
STACK3_TOP  equ 0xE000
EFL_R3      equ 0x00000202      ; IOPL 0, IF

%macro DESC 4                   ; base, limit, access byte, flags nibble (G, D/B)
    dw (%2) & 0xFFFF
    dw (%1) & 0xFFFF
    db ((%1) >> 16) & 0xFF
    db %3
    db (((%2) >> 16) & 0x0F) | ((%4) << 4)
    db ((%1) >> 24) & 0xFF
%endmacro

; One case: the flags, the expected error code and the address of the instruction, then the
; instruction. %1: vector, or -1 for CC, -2 for CE. Assembles in 16- and in 32-bit code.
%macro PINT 2
    pushfd
    pop dword [exp_efl]
    mov word [exp_err], %2
    mov dword [exp_ip], %%i
%%i:
%if %1 == -1
    db 0xCC
%elif %1 == -2
    db 0xCE
%else
    db 0xCD, %1
%endif
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    lgdt [gdt_desc]
    lidt [idt_desc]
    mov eax, cr0
    or eax, 1
    mov cr0, eax
    jmp SEL_CODE0:pm_entry

; ---------------------------------------------------------------------------------------------
; Ring 0: the parts
; ---------------------------------------------------------------------------------------------
pm_entry:
    mov ax, SEL_DATA0
    mov ds, ax
    mov es, ax
    mov ax, SEL_STACK0
    mov ss, ax
    mov sp, STACK0_TOP
    mov ax, SEL_TSS
    ltr ax
    ; the eight IDT entries 50h-57h that are not gates
    mov si, bad_entries
    mov di, idt + 0x50 * 8
    mov cx, 8 * 8
    rep movsb

    mov word [part], 1
    mov word [hmode], 2
    mov dword [exp_cs], SEL_CODE3
    mov word [next_step], step2
    mov bx, r3_sweep
    mov cx, SEL_CODE3
    jmp enter_ring3
step2:
    mov word [part], 2
    mov dword [exp_cs], SEL_CODE3_32
    mov word [next_step], step3
    mov bx, r3_use32
    mov cx, SEL_CODE3_32
    jmp enter_ring3
step3:
    mov word [part], 3
    mov word [hmode], 3
    mov dword [exp_cs], SEL_CODE0
%assign v 0x50
%rep 8
    mov [exp_hsp], sp
    sub word [exp_hsp], 0x10
    PINT v, v * 8 + 2
%assign v v+1
%endrep
    mov word [part], 4
    mov word [hmode], 2
    mov dword [exp_cs], SEL_CODE3
    mov word [next_step], step5
    mov bx, r3_bad
    mov cx, SEL_CODE3
    jmp enter_ring3
step5:
    mov byte [idt + 13 * 8 + 5], 0x8F       ; gate 13: 386 trap gate
    mov word [part], 5
    mov word [next_step], step6
    mov bx, r3_trap
    mov cx, SEL_CODE3
    jmp enter_ring3
step6:
    mov word [idt + 13 * 8], gp286_handler  ; gate 13: 286 interrupt gate
    mov byte [idt + 13 * 8 + 5], 0x86
    mov word [part], 6
    mov word [next_step], step7
    mov bx, r3_g286
    mov cx, SEL_CODE3
    jmp enter_ring3
step7:
    mov word [idt + 13 * 8], gp_handler     ; gate 13: 386 interrupt gate again
    mov byte [idt + 13 * 8 + 5], 0x8E
    mov word [part], 7
    mov word [next_step], step8
    mov bx, r3_loop
    mov cx, SEL_CODE3
    jmp enter_ring3
step8:
    mov ax, 0x600D
    out DATA_PORT, ax
    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

; BX = IP, CX = CS: enter ring 3 on an empty ring-0 stack.
enter_ring3:
    mov sp, STACK0_TOP
    push dword SEL_STACK3       ; SS
    push dword STACK3_TOP       ; ESP
    push dword EFL_R3           ; EFLAGS
    movzx ecx, cx
    push ecx                    ; CS
    movzx ebx, bx
    push ebx                    ; EIP
    iretd

; A HLT ended the part: drop the frame, continue with the next step.
part_end:
    mov sp, STACK0_TOP
    mov ax, SEL_DATA0
    mov ds, ax
    jmp word [next_step]

; ---------------------------------------------------------------------------------------------
; #GP handler, 386 gate: hmode 2 = from ring 3 (ESP and SS in the frame), 3 = from ring 0
; ---------------------------------------------------------------------------------------------
gp_handler:
    mov bp, sp
    mov cx, ds
    mov ax, SEL_DATA0
    mov ds, ax
    mov [in_ds], cx
    pushf
    pop word [h_flags]
    mov ax, ss
    mov [h_ss], ax
    mov si, [ss:bp + 4]         ; the instruction (every code base is 10000h)
    cmp byte [si], 0xF4
    jne .case
    cmp dword [ss:bp], 0
    jne .case
    jmp part_end
.case:
    mov ax, 0x01                ; error code
    mov ebx, [ss:bp]
    movzx ecx, word [exp_err]
    cmp ebx, ecx
    jne fail
    mov ax, 0x02                ; EIP: the instruction
    mov ebx, [ss:bp + 4]
    cmp ebx, [exp_ip]
    jne fail
    mov ax, 0x03                ; CS
    mov ebx, [ss:bp + 8]
    cmp ebx, [exp_cs]
    jne fail
    mov ax, 0x04                ; EFLAGS: the flags before the instruction, with RF
    mov ebx, [ss:bp + 0x0C]
    mov ecx, [exp_efl]
    or ecx, 0x00010000
    cmp ebx, ecx
    jne fail
    cmp word [hmode], 3
    je .same
    mov ax, 0x05                ; ESP
    mov ebx, [ss:bp + 0x10]
    cmp ebx, STACK3_TOP
    jne fail
    mov ax, 0x06                ; SS
    mov ebx, [ss:bp + 0x14]
    cmp ebx, SEL_STACK3
    jne fail
    mov ax, 0x0B                ; handler SP: six dwords below ESP0
    movzx ebx, bp
    cmp bx, STACK0_TOP - 0x18
    jne fail
    jmp .common
.same:
    mov ax, 0x0B                ; handler SP: four dwords below the INT's SP
    movzx ebx, bp
    cmp bx, [exp_hsp]
    jne fail
.common:
    mov ax, 0x0C                ; handler SS
    movzx ebx, word [h_ss]
    cmp bx, SEL_STACK0
    jne fail
    mov ax, [part]
    or ax, 0x0D00
    out DATA_PORT, ax
    mov ax, [ss:bp]
    out DATA_PORT, ax
    mov ax, [ss:bp + 4]
    out DATA_PORT, ax
    mov ax, [ss:bp + 0x0C]
    out DATA_PORT, ax
    mov ax, [ss:bp + 0x0E]
    out DATA_PORT, ax
    mov ax, bp
    out DATA_PORT, ax
    mov ax, [in_ds]
    out DATA_PORT, ax
    mov ax, [h_flags]
    out DATA_PORT, ax
    mov si, [ss:bp + 4]
    mov ax, 2
    cmp byte [si], 0xCD
    je .len
    mov ax, 1
.len:
    add [ss:bp + 4], ax         ; past the instruction
    and byte [ss:bp + 0x0E], 0xFE ; RF off in the image
    mov ax, [in_ds]
    mov ds, ax
    add sp, 4
    iretd

; ---------------------------------------------------------------------------------------------
; #GP handler, 286 interrupt gate (part 6, from ring 3): error code, IP, CS, FLAGS, SP, SS words
; ---------------------------------------------------------------------------------------------
gp286_handler:
    mov bp, sp
    mov cx, ds
    mov ax, SEL_DATA0
    mov ds, ax
    mov [in_ds], cx
    pushf
    pop word [h_flags]
    mov ax, ss
    mov [h_ss], ax
    mov si, [ss:bp + 2]
    cmp byte [si], 0xF4
    jne .case
    cmp word [ss:bp], 0
    jne .case
    jmp part_end
.case:
    mov ax, 0x31                ; error code
    movzx ebx, word [ss:bp]
    cmp bx, [exp_err]
    jne fail
    mov ax, 0x32                ; IP
    movzx ebx, word [ss:bp + 2]
    cmp bx, [exp_ip]
    jne fail
    mov ax, 0x33                ; CS
    movzx ebx, word [ss:bp + 4]
    cmp bx, SEL_CODE3
    jne fail
    mov ax, 0x34                ; FLAGS (RF is not in a 16-bit image)
    movzx ebx, word [ss:bp + 6]
    cmp bx, [exp_efl]
    jne fail
    mov ax, 0x35                ; SP
    movzx ebx, word [ss:bp + 8]
    cmp bx, STACK3_TOP
    jne fail
    mov ax, 0x36                ; SS
    movzx ebx, word [ss:bp + 0x0A]
    cmp bx, SEL_STACK3
    jne fail
    mov ax, 0x3B                ; handler SP: six words below ESP0
    movzx ebx, bp
    cmp bx, STACK0_TOP - 0x0C
    jne fail
    mov ax, 0x3C
    movzx ebx, word [h_ss]
    cmp bx, SEL_STACK0
    jne fail
    mov ax, [part]
    or ax, 0x2D00
    out DATA_PORT, ax
    mov ax, [ss:bp]
    out DATA_PORT, ax
    mov ax, [ss:bp + 2]
    out DATA_PORT, ax
    mov ax, [ss:bp + 6]
    out DATA_PORT, ax
    xor ax, ax
    out DATA_PORT, ax
    mov ax, bp
    out DATA_PORT, ax
    mov ax, [in_ds]
    out DATA_PORT, ax
    mov ax, [h_flags]
    out DATA_PORT, ax
    mov si, [ss:bp + 2]
    mov ax, 2
    cmp byte [si], 0xCD
    je .len
    mov ax, 1
.len:
    add [ss:bp + 2], ax
    mov ax, [in_ds]
    mov ds, ax
    add sp, 2
    iret

; Any other vector: its stub pushed the vector number.
other_common:
    mov bp, sp
    mov ax, SEL_DATA0
    mov ds, ax
    mov ax, 0xE0
    movzx ebx, word [ss:bp]
    ; fall through
; AX = check, EBX = the value found
fail:
    or ax, 0xFA00
    out DATA_PORT, ax
    mov ax, bx
    out DATA_PORT, ax
    shr ebx, 16
    mov ax, bx
    out DATA_PORT, ax
    mov ax, [part]
    out DATA_PORT, ax
    mov ax, [exp_ip]
    out DATA_PORT, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

stubs:
%assign v 0
%rep 256
    push strict word v
    jmp near other_common
%assign v v+1
%endrep
stubs_end:
%if (stubs_end - stubs) != 256 * 6
%error "stubs are not 6 bytes each"
%endif

; ---------------------------------------------------------------------------------------------
; Ring-3 guests (DS = SEL_DATA3, SS:SP = SEL_STACK3:E000h)
; ---------------------------------------------------------------------------------------------
r3_sweep:
    mov ax, SEL_DATA3
    mov ds, ax
%assign v 0
%rep 256
    PINT v, v * 8 + 2
%assign v v+1
%endrep
    mov dword [exp_ip], 0xFFFF
    hlt

r3_bad:
    mov ax, SEL_DATA3
    mov ds, ax
%assign v 0x50
%rep 8
    PINT v, v * 8 + 2
%assign v v+1
%endrep
    mov dword [exp_ip], 0xFFFF
    hlt

r3_trap:
    mov ax, SEL_DATA3
    mov ds, ax
    PINT 0x21, 0x21 * 8 + 2
    PINT 0x00, 0x00 * 8 + 2
    PINT -1, 3 * 8 + 2
    mov dword [exp_ip], 0xFFFF
    hlt

r3_g286:
    mov ax, SEL_DATA3
    mov ds, ax
    PINT 0x21, 0x21 * 8 + 2
    PINT 0x80, 0x80 * 8 + 2
    PINT -1, 3 * 8 + 2
    mov al, 0x7F
    add al, 1                   ; OF = 1
    PINT -2, 4 * 8 + 2
    mov dword [exp_ip], 0xFFFF
    hlt

r3_loop:
    mov ax, SEL_DATA3
    mov ds, ax
    mov word [loop_n], 64
.l:
    PINT 0x21, 0x21 * 8 + 2
    dec word [loop_n]
    jnz .l
    mov dword [exp_ip], 0xFFFF
    hlt

BITS 32
r3_use32:
    mov ax, SEL_DATA3
    mov ds, ax
    PINT 0x00, 0x00 * 8 + 2
    PINT 0x0D, 0x0D * 8 + 2
    PINT 0x21, 0x21 * 8 + 2
    PINT 0x80, 0x80 * 8 + 2
    PINT 0xFF, 0xFF * 8 + 2
    PINT -1, 3 * 8 + 2
    PINT 3, 3 * 8 + 2
    mov al, 0x7F
    add al, 1                   ; OF = 1
    PINT -2, 4 * 8 + 2
    mov dword [exp_ip], 0xFFFF
    hlt
BITS 16

; ---------------------------------------------------------------------------------------------
; Data
; ---------------------------------------------------------------------------------------------
align 4
exp_ip      dd 0
exp_efl     dd 0
exp_cs      dd 0
exp_err     dw 0
exp_hsp     dw 0
part        dw 0
hmode       dw 0
next_step   dw 0
loop_n      dw 0
in_ds       dw 0
h_flags     dw 0
h_ss        dw 0

; IDT entries 50h-57h: not gates (offset, selector, 0, access byte, offset high)
align 8
bad_entries:
    dw 0x1234, SEL_CODE0
    db 0, 0x80                  ; 50h: type 0, present, DPL 0
    dw 0
    dw 0x1234, SEL_CODE0
    db 0, 0xF2                  ; 51h: data segment, DPL 3
    dw 0
    dw 0x1234, SEL_CODE0
    db 0, 0xFA                  ; 52h: code segment, DPL 3
    dw 0
    dw 0x1234, SEL_CODE0
    db 0, 0xE9                  ; 53h: available 386 TSS, DPL 3
    dw 0
    dw 0x1234, SEL_CODE0
    db 0, 0xE2                  ; 54h: LDT, DPL 3
    dw 0
    dw 0x1234, SEL_CODE0
    db 0, 0xEC                  ; 55h: 386 call gate, DPL 3
    dw 0
    dw 0x1234, SEL_CODE0
    db 0, 0xE4                  ; 56h: 286 call gate, DPL 3
    dw 0
    dw 0x1234, SEL_CODE0
    db 0, 0x68                  ; 57h: type 8, not present, DPL 3
    dw 0

align 8
gdt:
    dq 0
    DESC 0x10000, 0xFFFF, 0x9A, 0x0                 ; 08 ring-0 USE16 code
    DESC 0x10000, 0xFFFF, 0x92, 0x0                 ; 10 ring-0 data
    DESC 0x30000, 0xFFFF, 0x92, 0x0                 ; 18 ring-0 stack
    DESC 0x10000 + (tss - $$), 0x67, 0x89, 0x0      ; 20 386 TSS
    DESC 0x10000, 0xFFFF, 0xFA, 0x0                 ; 28 ring-3 USE16 code
    DESC 0x10000, 0xFFFF, 0xFA, 0x4                 ; 30 ring-3 USE32 code
    DESC 0x10000, 0xFFFF, 0xF2, 0x0                 ; 38 ring-3 data
    DESC 0x40000, 0xFFFF, 0xF2, 0x0                 ; 40 ring-3 stack
gdt_end:
gdt_desc:
    dw gdt_end - gdt - 1
    dd gdt + 0x10000

align 8
idt:
%assign v 0
%rep 256
%if v == 13
    dw gp_handler
%else
    dw stubs + v * 6
%endif
    dw SEL_CODE0
    db 0, 0x8E                  ; 386 interrupt gate, DPL 0
    dw 0
%assign v v+1
%endrep
idt_end:
idt_desc:
    dw idt_end - idt - 1
    dd idt + 0x10000

align 4
tss:
    dd 0                        ; +00 link
    dd STACK0_TOP               ; +04 ESP0
    dd SEL_STACK0               ; +08 SS0
    times 22 dd 0               ; +0C .. +60
    dw 0                        ; +64 T
    dw 104                      ; +66 I/O map base: none
