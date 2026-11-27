; P2i Lab (r1 v86int, TAG V86INT, study ip-1): a page fault during the delivery of the #GP that
; the changed core's private prologue (ucode AA0-AB7) raises for a software INT n whose gate
; check fails. A #PF after a contributory exception is delivered as such (i486 PRM 9.9.8, not a
; double fault), with the frame of the INT instruction (EIP and ESP as the prologue restores
; them); the handler maps the page, the INT restarts and its #GP is delivered. Run on base7 and
; on the changed core at the Fast, DX2-66 and DX-33 settings: the words sent to port E4 must be
; the same (tests/p2i/e4_diff.sh). Paging from the JSON: directory at 0, table at 1000h.
;
; Part 1, V86 at IOPL 3: the IDT straddles a page boundary: gates 00h-0Dh lie on 11000h, 0Eh-FFh
; on 12000h. With 11000h not present, INT 21h (gate DPL 0) -> #GP(10Ah) -> reading gate 13
; faults: #PF (supervisor read, CR2 = 11FF8h or 11FFCh); the #PF handler maps the page and returns
; to the INT; INT 21h -> #GP(10Ah) delivered. Then INT 80h -> #GP(402h).
; Part 2, ring 3 (IOPL 3): gate 13 leads to a ring-1 handler (code DPL 1), whose stack (SS1:ESP1
; of the TSS, page 50000h) is not present: INT 21h -> #GP(10Ah) -> the pushes on the ring-1 stack
; fault: #PF (CR2 in 50000h, delivered on the ring-0 stack); the handler maps the page and
; returns to the INT; INT 21h -> #GP(10Ah) delivered to ring 1. Then INT 80h.
; INT 31h (gate DPL 3) ends a part.
; Words: the #PF handler sends 0E00h + part, error code, CR2 low, CR2 high, EIP - the INT's
; address, CS, EFLAGS low, EFLAGS high, SP; the #GP handlers check their frame as
; p2i_r1_v86int_v86 does and send 0D00h + part (ring 0) or 1D00h + part (ring 1), error code,
; EIP, EFLAGS low, EFLAGS high, SP, DS on entry, CS. At the end 600Dh goes to port E4 and 01 to
; port E0; a failed check sends FAxxh, the value (two words), the part, the expected EIP and FF
; to port E0. At Fast the changed core takes about 24 (V86) / 22 (ring 3) core cycles less per
; software INT through the new words: 6 here.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

SEL_CODE0   equ 0x08            ; ring-0 USE16 code, base 10000h
SEL_DATA0   equ 0x10            ; ring-0 data, base 10000h
SEL_STACK0  equ 0x18            ; ring-0 stack, base 30000h
SEL_TSS     equ 0x20            ; 386 TSS
SEL_CODE3   equ 0x2B            ; ring-3 USE16 code, base 10000h
SEL_FLAT    equ 0x30            ; ring-0 data, base 0, 4 GB
SEL_DATA3   equ 0x3B            ; ring-3 data, base 10000h
SEL_STACK3  equ 0x43            ; ring-3 stack, base 40000h
SEL_CODE1   equ 0x49            ; ring-1 USE16 code, base 10000h
SEL_STACK1  equ 0x51            ; ring-1 stack, base 50000h
STACK0_TOP  equ 0xF000
STACK1_TOP  equ 0x1000
STACK3_TOP  equ 0xE000
V86_SEG     equ 0x1000
V86_SP      equ 0xE000
EFL_IOPL3   equ 0x00023202      ; VM, IOPL 3, IF
EFL_R3      equ 0x00003202      ; IOPL 3 (the ring-1 handler writes to the ports), IF
PTE_IDT     equ 0x1000 + 0x11 * 4   ; page 11000h: gates 00h-0Dh
PTE_STK1    equ 0x1000 + 0x50 * 4   ; page 50000h: the ring-1 stack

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

    jmp near main

; the IDT: gates 00h-0Dh end page 11000h (nothing else on that page), 0Eh-FFh begin 12000h
    times 0x1F90 - ($ - $$) db 0
idt:
%assign v 0
%rep 256
%if v == 13
    dw gp_handler
%elif v == 14
    dw pf_handler
%elif v == 0x31
    dw svc_end
%else
    dw stubs + v * 6
%endif
    dw SEL_CODE0
%if v == 0x31
    db 0, 0xEE                  ; DPL 3: the end of a part
%else
    db 0, 0x8E
%endif
    dw 0
%assign v v+1
%endrep
idt_end:
%if (idt + 13 * 8 - $$) != 0x1FF8
%error "gate 13 must end page 11000h"
%endif

main:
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
    xor eax, eax
    mov cr3, eax
    mov eax, cr0
    or eax, 0x80000000
    mov cr0, eax
    jmp short .paged
.paged:
    ; part 1: V86, gate 13's page not present
    mov ax, SEL_FLAT
    mov es, ax
    and byte [es:PTE_IDT], 0xFE
    call flush
    mov word [part], 1
    mov word [pf_count], 0
    mov word [next_step], step2
    mov sp, STACK0_TOP
    push dword V86_SEG          ; GS
    push dword V86_SEG          ; FS
    push dword V86_SEG          ; DS
    push dword V86_SEG          ; ES
    push dword V86_SEG          ; SS
    push dword V86_SP           ; ESP
    push dword EFL_IOPL3        ; EFLAGS
    push dword V86_SEG          ; CS
    push dword g_p1             ; EIP
    iretd
step2:
    call map_all
    ; part 2: ring 3, gate 13 to the ring-1 handler, the ring-1 stack page not present
    mov word [idt + 13 * 8], gp1_handler
    mov word [idt + 13 * 8 + 2], SEL_CODE1
    mov ax, SEL_FLAT
    mov es, ax
    and byte [es:PTE_STK1], 0xFE
    call flush
    mov word [part], 2
    mov word [pf_count], 0
    mov word [next_step], step3
    mov sp, STACK0_TOP
    push dword SEL_STACK3
    push dword STACK3_TOP
    push dword EFL_R3
    push dword SEL_CODE3
    push dword r3_p2
    iretd
step3:
    call map_all
    mov word [idt + 13 * 8], gp_handler
    mov word [idt + 13 * 8 + 2], SEL_CODE0
    mov ax, 0x600D
    out DATA_PORT, ax
    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $

flush:
    mov eax, cr3
    mov cr3, eax
    ret

; both pages present again (ES is left on the flat selector)
map_all:
    mov ax, SEL_FLAT
    mov es, ax
    or byte [es:PTE_IDT], 0x01
    or byte [es:PTE_STK1], 0x01
    jmp flush

; INT 31h (DPL 3): the part is over
svc_end:
part_end:
    mov sp, STACK0_TOP
    mov ax, SEL_DATA0
    mov ds, ax
    jmp word [next_step]

; ---------------------------------------------------------------------------------------------
; #PF handler (ring 0): record, map the pages, return to the faulting instruction
; ---------------------------------------------------------------------------------------------
pf_handler:
    mov bp, sp
    mov cx, ds
    mov ax, SEL_DATA0
    mov ds, ax
    mov [in_ds], cx
    mov ax, [part]
    or ax, 0x0E00
    out DATA_PORT, ax
    mov ax, [ss:bp]             ; error code
    out DATA_PORT, ax
    mov eax, cr2
    out DATA_PORT, ax
    shr eax, 16
    out DATA_PORT, ax
    mov ax, [ss:bp + 4]         ; EIP - the INT's address (0: a restartable fault)
    sub ax, [exp_ip]
    out DATA_PORT, ax
    mov ax, [ss:bp + 8]         ; CS
    out DATA_PORT, ax
    mov ax, [ss:bp + 0x0C]      ; EFLAGS
    out DATA_PORT, ax
    mov ax, [ss:bp + 0x0E]
    out DATA_PORT, ax
    mov ax, bp
    out DATA_PORT, ax
    inc word [pf_count]
    mov ax, 0x40                ; more than 2 page faults in a part: a loop
    movzx ebx, word [pf_count]
    cmp bx, 2
    ja fail
    call map_all
    mov ax, [in_ds]
    mov ds, ax
    add sp, 4
    iretd

; ---------------------------------------------------------------------------------------------
; #GP handler, ring 0 (part 1): a V86 frame with an error code
; ---------------------------------------------------------------------------------------------
gp_handler:
    mov bp, sp
    mov cx, ds
    mov ax, SEL_DATA0
    mov ds, ax
    mov [in_ds], cx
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
    mov ax, 0x06
    mov ebx, [ss:bp + 0x14]
    cmp ebx, V86_SEG
    jne fail
    mov ax, 0x0B
    movzx ebx, bp
    cmp bx, STACK0_TOP - 0x28
    jne fail
    mov ax, [part]
    or ax, 0x0D00
    call record
    mov ax, cs
    out DATA_PORT, ax
    add word [ss:bp + 4], 2
    and byte [ss:bp + 0x0E], 0xFE
    mov ax, [in_ds]
    mov ds, ax
    add sp, 4
    iretd

; ---------------------------------------------------------------------------------------------
; #GP handler, ring 1 (part 2): a ring-3 frame with an error code on the ring-1 stack
; ---------------------------------------------------------------------------------------------
gp1_handler:
    mov bp, sp
    mov cx, ds
    mov ax, SEL_DATA3           ; DPL 3: usable at CPL 1
    mov ds, ax
    mov [in_ds], cx
    mov ax, 0x11
    mov ebx, [ss:bp]
    movzx ecx, word [exp_err]
    cmp ebx, ecx
    jne fail1
    mov ax, 0x12
    mov ebx, [ss:bp + 4]
    cmp ebx, [exp_ip]
    jne fail1
    mov ax, 0x13
    mov ebx, [ss:bp + 8]
    cmp ebx, SEL_CODE3
    jne fail1
    mov ax, 0x14
    mov ebx, [ss:bp + 0x0C]
    mov ecx, [exp_efl]
    or ecx, 0x00010000
    cmp ebx, ecx
    jne fail1
    mov ax, 0x15
    mov ebx, [ss:bp + 0x10]
    cmp ebx, STACK3_TOP
    jne fail1
    mov ax, 0x16
    mov ebx, [ss:bp + 0x14]
    cmp ebx, SEL_STACK3
    jne fail1
    mov ax, 0x1B                ; six dwords below ESP1
    movzx ebx, bp
    cmp bx, STACK1_TOP - 0x18
    jne fail1
    mov ax, 0x1C
    mov bx, ss
    movzx ebx, bx
    cmp bx, SEL_STACK1
    jne fail1
    mov ax, [part]
    or ax, 0x1D00
    call record
    mov ax, cs
    out DATA_PORT, ax
    add word [ss:bp + 4], 2
    and byte [ss:bp + 0x0E], 0xFE
    mov ax, [in_ds]
    mov ds, ax
    add sp, 4
    iretd

; 7 words: AX, error code, EIP, EFLAGS low, EFLAGS high, SP, DS on entry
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
    mov ax, bp
    out DATA_PORT, ax
    mov ax, [in_ds]
    out DATA_PORT, ax
    ret

other_common:
    mov bp, sp
    mov ax, SEL_DATA0
    mov ds, ax
    mov ax, 0xE0
    movzx ebx, word [ss:bp]
fail:
    call fail_words
    hlt
    jmp $
fail1:                          ; at CPL 1: no HLT (it would raise #GP)
    call fail_words
    jmp $
fail_words:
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
    ret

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
g_p1:                           ; V86: CS = DS = ... = 1000h
    GINT 0x21, 0x21 * 8 + 2
    GINT 0x80, 0x80 * 8 + 2
    mov dword [exp_ip], 0xFFFF
    int 0x31

r3_p2:
    mov ax, SEL_DATA3
    mov ds, ax
    GINT 0x21, 0x21 * 8 + 2
    GINT 0x80, 0x80 * 8 + 2
    mov dword [exp_ip], 0xFFFF
    int 0x31

; ---------------------------------------------------------------------------------------------
; Data
; ---------------------------------------------------------------------------------------------
align 4
exp_ip      dd 0
exp_efl     dd 0
exp_err     dw 0
part        dw 0
pf_count    dw 0
next_step   dw 0
in_ds       dw 0

align 8
gdt:
    dq 0
    DESC 0x10000, 0xFFFF, 0x9A, 0x0                 ; 08 ring-0 USE16 code
    DESC 0x10000, 0xFFFF, 0x92, 0x0                 ; 10 ring-0 data
    DESC 0x30000, 0xFFFF, 0x92, 0x0                 ; 18 ring-0 stack
    DESC 0x10000 + (tss - $$), 0x67, 0x89, 0x0      ; 20 386 TSS
    DESC 0x10000, 0xFFFF, 0xFA, 0x0                 ; 28 ring-3 USE16 code
    DESC 0, 0xFFFFF, 0x92, 0xC                      ; 30 flat data, 4 GB
    DESC 0x10000, 0xFFFF, 0xF2, 0x0                 ; 38 ring-3 data
    DESC 0x40000, 0xFFFF, 0xF2, 0x0                 ; 40 ring-3 stack
    DESC 0x10000, 0xFFFF, 0xBA, 0x0                 ; 48 ring-1 USE16 code
    DESC 0x50000, 0xFFFF, 0xB2, 0x0                 ; 50 ring-1 stack
gdt_end:
gdt_desc:
    dw gdt_end - gdt - 1
    dd gdt + 0x10000
idt_desc:
    dw idt_end - idt - 1
    dd idt + 0x10000

align 4
tss:
    dd 0                        ; +00 link
    dd STACK0_TOP               ; +04 ESP0
    dd SEL_STACK0               ; +08 SS0
    dd STACK1_TOP               ; +0C ESP1
    dd SEL_STACK1               ; +10 SS1
    times 20 dd 0               ; +14 .. +60
    dw 0                        ; +64 T
    dw 104                      ; +66 I/O map base: none
