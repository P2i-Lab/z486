; p2i_tgtsum: a routine whose first instruction is a relative branch, called from 16-bit code: every kind of branch, taken and not (tgtsum). The words
; demanded are a real Intel processor's (i5, /dev/kvm).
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
; a routine whose first instruction is a relative branch, called from 16-bit code: the branch can issue beside the CALL's last word, before the
; EIP register holds the routine's address (MS-DOS does this: a CALL to a routine that starts with JMP). Every kind of branch, taken and not
; taken, at every place of its cache line, called by CALL rel, CALL r and CALL m, cold and warm.
; words of a case: CA0000nn, the signature of the ways that were taken, SP and CX at the end
    jmp tgo
BITS 16
%macro BAD 0                                ; must not run
    xor edx, 0x5A5A5A5A
    jmp short %%r
%%r: ret
%endmacro
%assign k 0
%rep 16
align 16
    times k nop
ta%[k]:
    jmp short la%[k]
    xor edx, 0x11111111
la%[k]:
    rol edx, 3
    add edx, 0x101 + k
    ret
align 16
    times k nop
tb%[k]:
    jz lb%[k]
    xor edx, 0x22222222
lb%[k]:
    rol edx, 3
    add edx, 0x202 + k
    ret
align 16
    times k nop
tc%[k]:
    jnz lc%[k]
    rol edx, 5
    add edx, 0x303 + k
    ret
lc%[k]:
    xor edx, 0x33333333
    ret
align 16
    times k nop
td%[k]:
    call ts1
    add edx, 0x404 + k
    ret
align 16
    times k nop
te%[k]:
    loop le%[k]
    xor edx, 0x44444444
    ret
le%[k]:
    rol edx, 7
    add edx, 0x505 + k
    ret
align 16
    times k nop
tf%[k]:
    jz near far_out
    BAD
align 16
    times k nop
tg%[k]:
    jmp near far_out
    BAD
align 16
    times k nop
th%[k]:
    jmp dword th_t%[k]                      ; 66 E9: a 32-bit displacement
    BAD
th_t%[k]:
    rol edx, 9
    add edx, 0x808 + k
    ret
%assign k k + 1
%endrep
ts1:
    rol edx, 1
    xor edx, 0x77
    ret
far_out:
    rol edx, 11
    add edx, 0x909
    ret
align 4
tfp: dw 0
%macro CALLS 1                              ; a routine called in the three ways, twice each; then behind one to four stores
%assign n 1
%rep 4
    mov cx, 5
    cmp cx, cx
%assign m 0
%rep n
    mov [dword 0x9000 + k * 64 + m * 0x410], edx
%assign m m + 1
%endrep
    call %1
%assign n n + 1
%endrep
%rep 2
    mov cx, 5
    cmp cx, cx
    push edx
    call %1
    pop ax
    pop ax
    cmp cx, cx
    call %1
    mov si, %1
    cmp cx, cx
    call si
    mov word [dword CODE_BASE + tfp], %1
    cmp cx, cx
    call word [dword CODE_BASE + tfp]
%endrep
%endmacro
go16:
    xor edx, edx
%assign k 0
%rep 16
    mov eax, 0xCA000000 + k + 1
    out DATA_PORT, eax
    CALLS ta%[k]
    CALLS tb%[k]
    mov eax, edx
    out DATA_PORT, eax
    CALLS tc%[k]
    CALLS td%[k]
    mov eax, edx
    out DATA_PORT, eax
    CALLS te%[k]
    movzx eax, cx
    out DATA_PORT, eax
    CALLS tf%[k]
    CALLS tg%[k]
    CALLS th%[k]
    mov eax, edx
    out DATA_PORT, eax
    movzx eax, sp
    out DATA_PORT, eax
%assign k k + 1
%endrep
    jmp dword 0x08:tback
BITS 32
tgo:
    mov word [CODE_BASE + gdt + 0x38], 0xFFFF       ; 38 = 16-bit code, the same base
    mov word [CODE_BASE + gdt + 0x38 + 2], CODE_BASE & 0xFFFF
    mov byte [CODE_BASE + gdt + 0x38 + 4], CODE_BASE >> 16
    mov byte [CODE_BASE + gdt + 0x38 + 5], 0x9B
    mov byte [CODE_BASE + gdt + 0x38 + 6], 0
    mov byte [CODE_BASE + gdt + 0x38 + 7], 0
    mov word [CODE_BASE + gdt + 0x40], 0xFFFF       ; 40 = the same, for writing (CS cannot be written through)
    lgdt [CODE_BASE + gdt_desc]
    jmp 0x38:go16
tback:

    mov al, 1
    out STATUS_PORT, al
    hlt
