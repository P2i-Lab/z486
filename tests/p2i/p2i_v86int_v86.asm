; P2i Lab (r1 v86int, TAG V86INT, study ip-1): software INT n, INT 3 and INTO in V86 mode.
;
; The change gives a software INT n / INT 3 / INTO whose gate check fails (gate DPL < CPL = 3, as
; for every V86 INT n of Windows and EMM386 at IOPL 3 through their DPL-0 gates) a private
; #GP(vector*8+2) prologue (ucode AA0-AB7, entered from 8C0). Run this program on base7 and on
; the changed core at the Fast, DX2-66 and DX-33 settings: the words sent to port E4 must be the
; same (tests/p2i/e4_diff.sh), and every #GP frame is also checked here against the i486 rules
; (status FF on the first difference). At Fast the changed core must take about 24 core cycles
; less per case of parts 1, 2, 4 (INT 3 / INTO only) and 5: 326 cases, about 7800 cycles less in
; "Total cycles"; parts 3 and 4 (INT n) are on unchanged paths.
;
; Part 1, IOPL 3: INT n for the 256 vectors through DPL-0 386 interrupt gates: #GP(n*8+2).
; Part 2, IOPL 3: INT 3 (CC), CD 03, INTO (CE) with OF = 1, CD 04: #GP(1Ah) / #GP(22h); INTO with
;         OF = 0: nothing.
; Part 3, IOPL 3: gate 40h made DPL 3: 16 x INT 40h delivered to the ring-0 handler (no #GP).
; Part 4, IOPL 0: INT n is IOPL-sensitive: #GP(0) (unchanged path); INT 3 and INTO are not:
;         #GP(1Ah) / #GP(22h) through the gates.
; Part 5, IOPL 3: 64 x INT 21h, #GP(10Ah).
; The #GP handler (ring 0, USE16, 386 interrupt gate) checks the error code, the saved EIP (the
; INT instruction), CS, EFLAGS (the guest's flags with VM and RF), ESP, SS, ES, DS, FS, GS, its
; own SP and SS, sends 8 words (0D00h + part, error code, EIP, EFLAGS low, EFLAGS high, handler
; SP, the OR of the null DS / ES / FS / GS it was entered with, handler FLAGS), then returns past
; the instruction with RF cleared in the image. The INT 40h handler does the same for its frame
; (4000h + part, 0, ...). A HLT in V86 mode (#GP(0) on a F4 byte) ends a part.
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
STACK0_TOP  equ 0xF000
V86_SEG     equ 0x1000
V86_SP      equ 0xE000
EFL_IOPL3   equ 0x00023202      ; VM, IOPL 3, IF
EFL_IOPL0   equ 0x00020202      ; VM, IOPL 0, IF

%macro DESC 4                   ; base, limit, access byte, flags nibble (G, D/B)
    dw (%2) & 0xFFFF
    dw (%1) & 0xFFFF
    db ((%1) >> 16) & 0xFF
    db %3
    db (((%2) >> 16) & 0x0F) | ((%4) << 4)
    db ((%1) >> 24) & 0xFF
%endmacro

; One guest case at IOPL 3: the flags (PUSHFD: VM and RF read 0), the expected error code and
; the address of the instruction, then the instruction. %1: vector, or -1 for CC, -2 for CE.
%macro GINT 2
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

; A direct INT n (a DPL-3 gate): no error code, the frame's EIP is past the instruction.
%macro GINTD 1
    pushfd
    pop dword [exp_efl]
    mov dword [exp_ip], %%i
%%i:
    db 0xCD, %1
%endmacro

; The same without PUSHFD (IOPL 0): exp_efl is set beforehand.
%macro GINT0 2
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
; Ring 0: the parts, one after the other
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

    mov word [part], 1
    mov word [next_step], step2
    mov eax, EFL_IOPL3
    mov bx, g_sweep
    jmp enter_v86
step2:
    mov word [part], 2
    mov word [next_step], step3
    mov eax, EFL_IOPL3
    mov bx, g_int3_into
    jmp enter_v86
step3:
    mov byte [idt + 0x40 * 8 + 5], 0xEE     ; gate 40h: DPL 3
    mov word [part], 3
    mov word [next_step], step4
    mov eax, EFL_IOPL3
    mov bx, g_direct
    jmp enter_v86
step4:
    mov byte [idt + 0x40 * 8 + 5], 0x8E     ; gate 40h: DPL 0 again
    mov word [part], 4
    mov word [next_step], step5
    mov dword [exp_efl], 0x00000202         ; the guest's flags (no PUSHFD at IOPL 0)
    mov eax, EFL_IOPL0
    mov bx, g_iopl0
    jmp enter_v86
step5:
    mov word [part], 5
    mov word [next_step], step6
    mov eax, EFL_IOPL3
    mov bx, g_loop
    jmp enter_v86
step6:
    mov ax, 0x600D
    out DATA_PORT, ax
    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

; EAX = EFLAGS, BX = IP: enter V86 mode at V86_SEG:BX on an empty ring-0 stack.
enter_v86:
    mov sp, STACK0_TOP
    push dword V86_SEG          ; GS
    push dword V86_SEG          ; FS
    push dword V86_SEG          ; DS
    push dword V86_SEG          ; ES
    push dword V86_SEG          ; SS
    push dword V86_SP           ; ESP
    push eax                    ; EFLAGS
    push dword V86_SEG          ; CS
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
; #GP handler (gate 13): a V86 frame with an error code
; ---------------------------------------------------------------------------------------------
gp_handler:
    mov bp, sp
    mov cx, ds
    mov dx, es
    mov si, fs
    mov di, gs
    mov ax, SEL_DATA0
    mov ds, ax
    mov [in_ds], cx
    mov [in_es], dx
    mov [in_fs], si
    mov [in_gs], di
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
    mov ax, 0x02                ; EIP: the INT instruction
    mov ebx, [ss:bp + 4]
    cmp ebx, [exp_ip]
    jne fail
    mov ax, 0x03                ; CS
    mov ebx, [ss:bp + 8]
    cmp ebx, V86_SEG
    jne fail
    mov ax, 0x04                ; EFLAGS: the guest's, with VM and RF
    mov ebx, [ss:bp + 0x0C]
    mov ecx, [exp_efl]
    or ecx, 0x00030000
    cmp ebx, ecx
    jne fail
    mov ax, 0x05                ; ESP
    mov ebx, [ss:bp + 0x10]
    cmp ebx, V86_SP
    jne fail
    mov ax, 0x06                ; SS
    mov ebx, [ss:bp + 0x14]
    cmp ebx, V86_SEG
    jne fail
    mov ax, 0x07                ; ES
    mov ebx, [ss:bp + 0x18]
    cmp ebx, V86_SEG
    jne fail
    mov ax, 0x08                ; DS
    mov ebx, [ss:bp + 0x1C]
    cmp ebx, V86_SEG
    jne fail
    mov ax, 0x09                ; FS
    mov ebx, [ss:bp + 0x20]
    cmp ebx, V86_SEG
    jne fail
    mov ax, 0x0A                ; GS
    mov ebx, [ss:bp + 0x24]
    cmp ebx, V86_SEG
    jne fail
    mov ax, 0x0B                ; handler SP: ten dwords below ESP0
    movzx ebx, bp
    cmp bx, STACK0_TOP - 0x28
    jne fail
    mov ax, 0x0C                ; handler SS = SS0
    movzx ebx, word [h_ss]
    cmp bx, SEL_STACK0
    jne fail
    mov ax, [part]
    or ax, 0x0D00
    call record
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
; INT 40h handler (gate 40h, DPL 3 in part 3): a V86 frame without error code
; ---------------------------------------------------------------------------------------------
dpl3_handler:
    mov bp, sp
    mov cx, ds
    mov dx, es
    mov si, fs
    mov di, gs
    mov ax, SEL_DATA0
    mov ds, ax
    mov [in_ds], cx
    mov [in_es], dx
    mov [in_fs], si
    mov [in_gs], di
    pushf
    pop word [h_flags]
    mov ax, ss
    mov [h_ss], ax
    mov ax, 0x21                ; EIP: after the INT
    mov ebx, [ss:bp]
    mov ecx, [exp_ip]
    add ecx, 2
    cmp ebx, ecx
    jne fail
    mov ax, 0x23                ; CS
    mov ebx, [ss:bp + 4]
    cmp ebx, V86_SEG
    jne fail
    mov ax, 0x24                ; EFLAGS: the guest's, with VM (no RF: a trap)
    mov ebx, [ss:bp + 8]
    mov ecx, [exp_efl]
    or ecx, 0x00020000
    cmp ebx, ecx
    jne fail
    mov ax, 0x25                ; ESP
    mov ebx, [ss:bp + 0x0C]
    cmp ebx, V86_SP
    jne fail
    mov ax, 0x26                ; SS
    mov ebx, [ss:bp + 0x10]
    cmp ebx, V86_SEG
    jne fail
    mov ax, 0x27                ; ES
    mov ebx, [ss:bp + 0x14]
    cmp ebx, V86_SEG
    jne fail
    mov ax, 0x28                ; DS
    mov ebx, [ss:bp + 0x18]
    cmp ebx, V86_SEG
    jne fail
    mov ax, 0x29                ; FS
    mov ebx, [ss:bp + 0x1C]
    cmp ebx, V86_SEG
    jne fail
    mov ax, 0x2A                ; GS
    mov ebx, [ss:bp + 0x20]
    cmp ebx, V86_SEG
    jne fail
    mov ax, 0x2B                ; handler SP: nine dwords below ESP0
    movzx ebx, bp
    cmp bx, STACK0_TOP - 0x24
    jne fail
    mov ax, 0x2C
    movzx ebx, word [h_ss]
    cmp bx, SEL_STACK0
    jne fail
    ; the record, with a 0 for the missing error code
    mov ax, [part]
    or ax, 0x4000
    out DATA_PORT, ax
    xor ax, ax
    out DATA_PORT, ax
    mov ax, [ss:bp]
    out DATA_PORT, ax
    mov ax, [ss:bp + 8]
    out DATA_PORT, ax
    mov ax, [ss:bp + 0x0A]
    out DATA_PORT, ax
    call record_tail
    mov ax, [in_ds]
    mov ds, ax
    iretd

; The 8-word record of a frame with an error code: AX = first word.
record:
    out DATA_PORT, ax
    mov ax, [ss:bp]
    out DATA_PORT, ax
    mov ax, [ss:bp + 4]
    out DATA_PORT, ax
    mov ax, [ss:bp + 0x0C]
    out DATA_PORT, ax
    mov ax, [ss:bp + 0x0E]
    out DATA_PORT, ax
record_tail:
    mov ax, bp
    out DATA_PORT, ax
    mov ax, [in_ds]
    or ax, [in_es]
    or ax, [in_fs]
    or ax, [in_gs]
    out DATA_PORT, ax
    mov ax, [h_flags]
    out DATA_PORT, ax
    ret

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

; 256 stubs of 6 bytes: push the vector, go to other_common.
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
; V86 guests (CS = DS = ES = FS = GS = SS = 1000h, SP = E000h)
; ---------------------------------------------------------------------------------------------
g_sweep:
%assign v 0
%rep 256
    GINT v, v * 8 + 2
%assign v v+1
%endrep
    mov dword [exp_ip], 0xFFFF
    hlt

g_int3_into:
    GINT -1, 3 * 8 + 2          ; CC
    GINT 3, 3 * 8 + 2           ; CD 03
    mov al, 0x7F
    add al, 1                   ; OF = 1
    GINT -2, 4 * 8 + 2          ; CE
    GINT 4, 4 * 8 + 2           ; CD 04
    mov al, 0
    add al, 1                   ; OF = 0
    mov dword [exp_ip], 0xFFFF
    db 0xCE                     ; INTO, OF = 0: no interrupt
    hlt

g_direct:
%rep 16
    GINTD 0x40
%endrep
    mov dword [exp_ip], 0xFFFF
    hlt

g_iopl0:
    GINT0 0x00, 0               ; INT n at IOPL 0: #GP(0)
    GINT0 0x21, 0
    GINT0 0x40, 0
    GINT0 0x80, 0
    GINT0 0xFF, 0
    GINT0 -1, 3 * 8 + 2         ; CC: not IOPL-sensitive
    mov al, 0x7F
    add al, 1                   ; OF, SF, AF: flags 0A92h
    mov dword [exp_efl], 0x00000A92
    GINT0 -2, 4 * 8 + 2         ; CE
    mov dword [exp_ip], 0xFFFF
    hlt

g_loop:
    mov word [loop_n], 64
.l:
    GINT 0x21, 0x21 * 8 + 2
    dec word [loop_n]
    jnz .l
    mov dword [exp_ip], 0xFFFF
    hlt

; ---------------------------------------------------------------------------------------------
; Data
; ---------------------------------------------------------------------------------------------
align 4
exp_ip      dd 0
exp_efl     dd 0
exp_err     dw 0
part        dw 0
next_step   dw 0
loop_n      dw 0
in_ds       dw 0
in_es       dw 0
in_fs       dw 0
in_gs       dw 0
h_flags     dw 0
h_ss        dw 0

align 8
gdt:
    dq 0
    DESC 0x10000, 0xFFFF, 0x9A, 0x0                 ; 08 ring-0 USE16 code
    DESC 0x10000, 0xFFFF, 0x92, 0x0                 ; 10 ring-0 data
    DESC 0x30000, 0xFFFF, 0x92, 0x0                 ; 18 ring-0 stack
    DESC 0x10000 + (tss - $$), 0x67, 0x89, 0x0      ; 20 386 TSS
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
%elif v == 0x40
    dw dpl3_handler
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
