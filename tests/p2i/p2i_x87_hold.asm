; P2i Lab (R13): register x87 instructions held behind a posted write (x87_unit reg_hold, fpu64),
; an interrupt that falls on every cycle of the sequence, and a page fault on the instruction that
; follows the held ones.
;
; The x87 is busy with a long FDIV (direct queue); FLD ST0 posts its command in the bridge behind
; it; FADD, FMUL and FSUB ST0,ST1 each find the bridge holding the command of the instruction
; before them and are held until the bridge takes theirs. An interrupt during a hold withdraws
; the command not yet taken, and the instruction runs the 80386 routine, which abandons it for
; the interrupt and runs it again after the handler. The handler runs FLD ST0 / FSTP ST0 (held
; too, behind what the main program posted). Then FST m32 to an absent page faults; the #PF
; handler maps the page and returns to the FST.
;
; One interrupt per round, requested DELAY cycles ahead, DELAY = FIRST..LAST. Each round: both
; results (each instruction exactly once, in order), the stored value, the empty x87 stack, one
; page fault and one interrupt more.
; Status port E0: 01 pass, FF fail with the delay of the failing round in the data port E4,
; FE unexpected page fault.

BITS 32
ORG 0

STATUS_PORT        equ 0xE0
DATA_PORT          equ 0xE4
SIGNAL_PORT        equ 0xE8
SIGNAL_CYCLES_PORT equ 0xEC
SIGNAL_VECTOR_PORT equ 0xF4
INTR_VECTOR        equ 0x20
FIRST              equ 2
LAST               equ 400

DATA_BASE   equ 0x20000000
FAULT_OFF   equ 0x00001000          ; the second data page, absent at each round's FST
OUT_OFF     equ 0x00000100
PTE_ADDR    equ 0x00002004          ; PTE of DATA_BASE + FAULT_OFF (through FS, base 0)
PTE_VALUE   equ 0x00021023          ; frame 21000h, present, writable, accessed
RES         equ OUT_OFF
COUNT       equ OUT_OFF + 0x70      ; interrupts taken
PFCOUNT     equ OUT_OFF + 0x74      ; page faults taken

align 8
gdt:
    dq 0
    dq 0x00cf9b010000ffff     ; 0x08: code, base 0x00010000
    dq 0x20cf93000000ffff     ; 0x10: data, base 0x20000000
    dq 0x30cf93000000ffff     ; 0x18: stack, base 0x30000000
    dq 0x00cf93000000ffff     ; 0x20: flat data, base 0 (page tables)
gdt_end:

gdt_desc:
    dw gdt_end - gdt - 1
    dd 0x00010000 + gdt

pf_handler:
    push eax
    mov eax, cr2
    and eax, 0xfffff000
    cmp eax, DATA_BASE + FAULT_OFF
    jne fail_fault
    cmp dword [ss:esp + 4], 2           ; supervisor, not present, write
    jne fail_fault
    cmp dword [ss:esp + 8], f1          ; at the FST
    jne fail_fault
    inc dword [PFCOUNT]
    mov dword [fs:PTE_ADDR], PTE_VALUE  ; map the page, return to the FST
    mov eax, cr3
    mov cr3, eax
    pop eax
    add esp, 4                          ; discard the error code
    iretd

int_handler:
    inc dword [COUNT]
    fld st0                             ; held behind what the main program posted
    fstp st0
    iretd

fail_fault:
    mov al, 0xFE
    out STATUS_PORT, al
    hlt

align 8
idt:
    times 14 dq 0
    dw pf_handler
    dw 0x0008
    db 0
    db 0x8e
    dw 0
    times (INTR_VECTOR - 15) dq 0
    dw int_handler
    dw 0x0008
    db 0
    db 0x8e
    dw 0
idt_end:

idt_desc:
    dw idt_end - idt - 1
    dd 0x00010000 + idt

f1000:  dd 1000.0
f8:     dd 8.0

times 0x200 - ($ - $$) db 0x90
start:
    cli
    lgdt [cs:gdt_desc]
    lidt [cs:idt_desc]
    mov esp, 0x8000
    mov ax, 0x20
    mov fs, ax
    mov dword [COUNT], 0
    mov dword [PFCOUNT], 0
    mov al, INTR_VECTOR
    out SIGNAL_VECTOR_PORT, al
    fninit
    sti
    mov esi, FIRST                      ; the delay of this round
    xor edi, edi                        ; rounds so far
next:
    mov dword [fs:PTE_ADDR], 0          ; the page absent for this round's FST
    mov eax, cr3
    mov cr3, eax
    inc edi
    mov eax, esi
    out SIGNAL_CYCLES_PORT, ax
    mov al, 1
    out SIGNAL_PORT, al

    fld dword [cs:f1000]
    fdiv dword [cs:f8]                  ; 125; a long instruction: the x87 stays busy
    fld st0                             ; posted in the bridge behind the divide: 125, 125
    fadd st0, st1                       ; held: 250, 125
    fmul st0, st1                       ; held: 31250, 125
    fsub st0, st1                       ; held: 31125, 125
f1: fst dword [FAULT_OFF]               ; #PF: the handler maps the page, the FST runs again
    fstp dword [RES]
    fstp dword [RES + 4]
    cmp dword [RES], 0x46F32A00         ; 31125.0
    jne fail
    cmp dword [RES + 4], 0x42FA0000     ; 125.0
    jne fail
    cmp dword [FAULT_OFF], 0x46F32A00
    jne fail
    fnstsw ax
    test ax, 0x3800                     ; the stack is empty again (TOP 0)
    jnz fail
    cmp dword [PFCOUNT], edi            ; one page fault per round
    jne fail

.wait:                                  ; the interrupt of this round
    cmp [COUNT], edi
    jb .wait
    jne fail

    inc esi
    cmp esi, LAST
    jbe next

    mov al, 0x01
    out STATUS_PORT, al
    hlt

fail:
    cli
    mov eax, esi
    out DATA_PORT, ax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
