; P2i Lab (r1 v86int, TAG V86INT, study ip-1): what follows the changed core's private
; #GP(vector*8+2) prologue (ucode AA0-AB7) when the #GP delivery itself meets gate 13 in another
; state. Run on base7 and on the changed core at the Fast, DX2-66 and DX-33 settings: the words
; sent to port E4 must be the same (tests/p2i/e4_diff.sh). The nested outcomes (#NP or #DF, and
; their error codes) are recorded, not judged: the comparison is the check. At Fast the changed
; core takes about 24 (V86) / 22 (ring 0, ring 3) core cycles less per software INT through the
; new words: 7 here (4 in V86 mode), about 160 cycles.
;
; Part 1, V86 at IOPL 3: gate 13 not present; INT 21h (gate 21h DPL 0).
; Part 2, ring 3: gate 13 not present; INT 21h.
; Part 3, V86 at IOPL 3: IDT limit 67h (gates 0-0Ch); INT 05h (gate DPL 0), so gate 13 lies past
;         the limit.
; Part 4, V86 at IOPL 3: gate 13 a 386 trap gate; INT 21h, INT 80h (checked as in
;         p2i_r1_v86int_v86, IF stays set in the handler), then HLT.
; Part 5, ring 0: gate 13 a task gate to a #GP task; INT 50h twice (IDT entry 50h: type 0, not a
;         gate). The task records its error code (on its own stack), the interrupted task's EIP
;         and EFLAGS (from its TSS), its back link and its own EFLAGS (NT), moves the interrupted
;         task's EIP past the INT and returns with IRET.
; The handlers of vectors 8, 10, 11, 12 and 14 record 8 words (vector << 8 + part, then the words
; at their SP: [0], [4] (low), [8], [0Ch], [0Eh], [10h], [14h], SP) and end the part: gate 13,
; the IDT limit are put back and the next part starts.
; The #GP handler records as in p2i_r1_v86int_v86 (0D00h + part, ...); a HLT in V86 mode ends a
; part through it. At the end 600Dh goes to port E4 and 01 to port E0.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

SEL_CODE0   equ 0x08            ; ring-0 USE16 code, base 10000h
SEL_DATA0   equ 0x10            ; ring-0 data, base 10000h
SEL_STACK0  equ 0x18            ; ring-0 stack, base 30000h
SEL_TSS     equ 0x20            ; 386 TSS of the main task
SEL_CODE3   equ 0x2B            ; ring-3 USE16 code, base 10000h
SEL_DATA3   equ 0x3B            ; ring-3 data, base 10000h
SEL_STACK3  equ 0x43            ; ring-3 stack, base 40000h
SEL_TSS_GP  equ 0x48            ; 386 TSS of the #GP task
STACK0_TOP  equ 0xF000
GPTASK_SP   equ 0x8000          ; the #GP task's stack, in the ring-0 stack segment
STACK3_TOP  equ 0xE000
V86_SEG     equ 0x1000
V86_SP      equ 0xE000
EFL_IOPL3   equ 0x00023202      ; VM, IOPL 3, IF
EFL_R3      equ 0x00000202

%macro DESC 4
    dw (%2) & 0xFFFF
    dw (%1) & 0xFFFF
    db ((%1) >> 16) & 0xFF
    db %3
    db (((%2) >> 16) & 0x0F) | ((%4) << 4)
    db ((%1) >> 24) & 0xFF
%endmacro

%macro GINT 2
    pushfd
    pop dword [exp_efl]
    mov word [exp_err], %2
    mov dword [exp_ip], %%i
%%i:
    db 0xCD, %1
%endmacro

; the vector-specific handlers of the nested faults: push the vector, go to nest_common
%macro NEST 1
nest_%1:
    push strict word %1
    jmp near nest_common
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

pm_entry:
    mov ax, SEL_DATA0
    mov ds, ax
    mov es, ax
    mov ax, SEL_STACK0
    mov ss, ax
    mov sp, STACK0_TOP
    mov ax, SEL_TSS
    ltr ax
    mov byte [idt + 0x50 * 8 + 5], 0x80     ; IDT entry 50h: type 0, not a gate

    ; part 1: V86, gate 13 not present
    mov byte [idt + 13 * 8 + 5], 0x0E
    mov word [part], 1
    mov word [next_step], step2
    mov eax, EFL_IOPL3
    mov bx, g_int21
    jmp enter_v86
step2:
    ; part 2: ring 3, gate 13 not present
    mov byte [idt + 13 * 8 + 5], 0x0E
    mov word [part], 2
    mov word [next_step], step3
    mov sp, STACK0_TOP
    push dword SEL_STACK3
    push dword STACK3_TOP
    push dword EFL_R3
    push dword SEL_CODE3
    push dword r3_int21
    iretd
step3:
    ; part 3: V86, IDT limit 67h
    lidt [idt_small]
    mov word [part], 3
    mov word [next_step], step4
    mov eax, EFL_IOPL3
    mov bx, g_int05
    jmp enter_v86
step4:
    ; part 4: V86, gate 13 a 386 trap gate
    mov byte [idt + 13 * 8 + 5], 0x8F
    mov word [part], 4
    mov word [next_step], step5
    mov eax, EFL_IOPL3
    mov bx, g_trap
    jmp enter_v86
step5:
    call restore
    ; part 5: ring 0, gate 13 a task gate
    mov word [part], 5
    mov word [idt + 13 * 8 + 2], SEL_TSS_GP
    mov byte [idt + 13 * 8 + 5], 0x85
    mov dword [exp_ip], .i1
.i1:
    int 0x50
    mov word [part], 6
    mov dword [exp_ip], .i2
.i2:
    int 0x50
    call restore
    mov ax, 0x600D
    out DATA_PORT, ax
    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

; gate 13 back to a present 386 interrupt gate to gp_handler, the full IDT limit
restore:
    mov word [idt + 13 * 8], gp_handler
    mov word [idt + 13 * 8 + 2], SEL_CODE0
    mov byte [idt + 13 * 8 + 5], 0x8E
    lidt [idt_desc]
    ret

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

part_end:
    mov sp, STACK0_TOP
    mov ax, SEL_DATA0
    mov ds, ax
    call restore
    jmp word [next_step]

; ---------------------------------------------------------------------------------------------
; #GP handler (V86 frames, part 4)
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
    mov si, [ss:bp + 4]
    cmp byte [si], 0xF4
    jne .case
    cmp dword [ss:bp], 0
    jne .case
    jmp part_end
.case:
    mov ax, 0x01
    mov ebx, [ss:bp]
    movzx ecx, word [exp_err]
    cmp ebx, ecx
    jne fail
    mov ax, 0x02
    mov ebx, [ss:bp + 4]
    cmp ebx, [exp_ip]
    jne fail
    mov ax, 0x03
    mov ebx, [ss:bp + 8]
    cmp ebx, V86_SEG
    jne fail
    mov ax, 0x04
    mov ebx, [ss:bp + 0x0C]
    mov ecx, [exp_efl]
    or ecx, 0x00030000
    cmp ebx, ecx
    jne fail
    mov ax, 0x05
    mov ebx, [ss:bp + 0x10]
    cmp ebx, V86_SP
    jne fail
    mov ax, 0x0B
    movzx ebx, bp
    cmp bx, STACK0_TOP - 0x28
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
    or ax, [in_es]
    or ax, [in_fs]
    or ax, [in_gs]
    out DATA_PORT, ax
    mov ax, [h_flags]
    out DATA_PORT, ax
    add word [ss:bp + 4], 2
    and byte [ss:bp + 0x0E], 0xFE
    mov ax, [in_ds]
    mov ds, ax
    add sp, 4
    iretd

; ---------------------------------------------------------------------------------------------
; Nested faults: record the words at SP and end the part
; ---------------------------------------------------------------------------------------------
NEST 8
NEST 10
NEST 11
NEST 12
NEST 14
nest_common:
    mov bp, sp
    mov ax, SEL_DATA0
    mov ds, ax
    mov ax, [ss:bp]             ; the vector
    shl ax, 8
    or ax, [part]
    out DATA_PORT, ax
    mov ax, [ss:bp + 2]         ; [0]: the error code
    out DATA_PORT, ax
    mov ax, [ss:bp + 6]         ; [4]: EIP
    out DATA_PORT, ax
    mov ax, [ss:bp + 0x0A]      ; [8]: CS
    out DATA_PORT, ax
    mov ax, [ss:bp + 0x0E]      ; [0Ch]: EFLAGS low
    out DATA_PORT, ax
    mov ax, [ss:bp + 0x10]      ; [0Eh]: EFLAGS high
    out DATA_PORT, ax
    mov ax, [ss:bp + 0x12]      ; [10h]: ESP (outer frames)
    out DATA_PORT, ax
    mov ax, [ss:bp + 0x16]      ; [14h]: SS (outer frames)
    out DATA_PORT, ax
    lea ax, [bp + 2]
    out DATA_PORT, ax
    jmp part_end

other_common:
    mov bp, sp
    mov ax, SEL_DATA0
    mov ds, ax
    mov ax, 0xE0
    movzx ebx, word [ss:bp]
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

; ---------------------------------------------------------------------------------------------
; The #GP task (TSS_GP): entered through gate 13 with NT set and its back link to the main task
; ---------------------------------------------------------------------------------------------
gp_task:
    mov bp, sp
    mov ax, [part]
    or ax, 0x7D00
    out DATA_PORT, ax
    mov ax, [ss:bp]             ; the error code
    out DATA_PORT, ax
    mov ax, bp                  ; SP after the error code's push
    out DATA_PORT, ax
    mov ax, [tss + 0x20]        ; the main task's EIP: the INT
    sub ax, [exp_ip]
    out DATA_PORT, ax
    mov ax, [tss + 0x24]        ; the main task's EFLAGS
    out DATA_PORT, ax
    mov ax, [tss_gp]            ; back link
    out DATA_PORT, ax
    pushfd
    pop eax
    out DATA_PORT, ax           ; own EFLAGS low (NT)
    mov ax, [tss_gp + 0x24]
    out DATA_PORT, ax
    add word [tss + 0x20], 2    ; past the INT
    mov sp, GPTASK_SP
    iret                        ; NT: back to the main task
    jmp gp_task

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
; Guests
; ---------------------------------------------------------------------------------------------
g_int21:
    GINT 0x21, 0x21 * 8 + 2
    mov dword [exp_ip], 0xFFFF
    hlt

g_int05:
    GINT 0x05, 0x05 * 8 + 2
    mov dword [exp_ip], 0xFFFF
    hlt

g_trap:
    GINT 0x21, 0x21 * 8 + 2
    GINT 0x80, 0x80 * 8 + 2
    mov dword [exp_ip], 0xFFFF
    hlt

r3_int21:
    mov ax, SEL_DATA3
    mov ds, ax
    GINT 0x21, 0x21 * 8 + 2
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
in_ds       dw 0
in_es       dw 0
in_fs       dw 0
in_gs       dw 0
h_flags     dw 0

align 8
gdt:
    dq 0
    DESC 0x10000, 0xFFFF, 0x9A, 0x0                 ; 08 ring-0 USE16 code
    DESC 0x10000, 0xFFFF, 0x92, 0x0                 ; 10 ring-0 data
    DESC 0x30000, 0xFFFF, 0x92, 0x0                 ; 18 ring-0 stack
    DESC 0x10000 + (tss - $$), 0x67, 0x89, 0x0      ; 20 main TSS
    DESC 0x10000, 0xFFFF, 0xFA, 0x0                 ; 28 ring-3 USE16 code
    DESC 0x10000, 0xFFFF, 0xFA, 0x4                 ; 30 (unused)
    DESC 0x10000, 0xFFFF, 0xF2, 0x0                 ; 38 ring-3 data
    DESC 0x40000, 0xFFFF, 0xF2, 0x0                 ; 40 ring-3 stack
    DESC 0x10000 + (tss_gp - $$), 0x67, 0x89, 0x0   ; 48 #GP task TSS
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
%elif v == 8
    dw nest_8
%elif v == 10
    dw nest_10
%elif v == 11
    dw nest_11
%elif v == 12
    dw nest_12
%elif v == 14
    dw nest_14
%else
    dw stubs + v * 6
%endif
    dw SEL_CODE0
    db 0, 0x8E
    dw 0
%assign v v+1
%endrep
idt_end:
idt_desc:
    dw idt_end - idt - 1
    dd idt + 0x10000
idt_small:
    dw 0x67                     ; gates 00h-0Ch
    dd idt + 0x10000

align 4
tss:
    dd 0                        ; +00 link
    dd STACK0_TOP               ; +04 ESP0
    dd SEL_STACK0               ; +08 SS0
    times 22 dd 0               ; +0C .. +60
    dw 0                        ; +64 T
    dw 104                      ; +66 I/O map base: none

align 4
tss_gp:
    dd 0                        ; +00 link
    dd STACK0_TOP               ; +04 ESP0
    dd SEL_STACK0               ; +08 SS0
    dd 0, 0, 0, 0               ; +0C ESP1, SS1, ESP2, SS2
    dd 0                        ; +1C CR3
    dd gp_task                  ; +20 EIP
    dd 0x00000002               ; +24 EFLAGS
    dd 0, 0, 0, 0               ; +28 EAX, ECX, EDX, EBX
    dd GPTASK_SP                ; +38 ESP
    dd 0, 0, 0                  ; +3C EBP, ESI, EDI
    dd SEL_DATA0                ; +48 ES
    dd SEL_CODE0                ; +4C CS
    dd SEL_STACK0               ; +50 SS
    dd SEL_DATA0                ; +54 DS
    dd SEL_DATA0                ; +58 FS
    dd SEL_DATA0                ; +5C GS
    dd 0                        ; +60 LDT
    dw 0                        ; +64 T
    dw 104                      ; +66 I/O map base: none
