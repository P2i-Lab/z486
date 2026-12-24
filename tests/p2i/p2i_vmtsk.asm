; p2i_vmtsk: a task switch into a virtual-8086 task, by five ways and out of three code segments, then an instruction that asks for the limit or the
; rights of one segment (vmtsk). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; h_vmts: A TASK SWITCH TO A VIRTUAL-8086 TASK (vmtsk): five ways there (JMP, CALL, a task gate, IRETD with NT, from the task itself through a task gate to a helper
; and back by its IRETD) out of three code segments (flat; 32 KB; 16 bits), then one action that asks for the limit or the rights of one segment, with the code
; at offset 0 or at 9000h. Per case: ca00NNNN, then vector, error code, EIP, CS, flags, ESP, SS, DS ES, FS GS, EAX of the exception or of the closing INT 40h.
    jmp near body
GD  equ 0x2C000
ID  equ 0x2E000
TA  equ 0x2D000                             ; the task at the start
TB  equ 0x2D100                             ; the virtual-8086 task
TH  equ 0x2D200                             ; the helper
CN  equ 0x2F900
WW  equ 0x2F904
CC  equ 0x2F908
OO  equ 0x2F90C
AA  equ 0x2F910
align 8
g2: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data 0
    DESC TA, 0x67, 0x89, 0x0                ; 18
    DESC TB, 0x67, 0x89, 0x0                ; 20
    DESC TH, 0x67, 0x89, 0x0                ; 28
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 30 as 08
    DESC CODE_BASE, 0x07FFF, 0x9B, 0x4      ; 38 code 0, 32 KB
    DESC CODE_BASE, 0x0FFFF, 0x9B, 0x0      ; 40 code 0, 16 bits
    DESC 0, 0x3F, 0x93, 0x4                 ; 48 data 0, small
g2e:
gd2: dw g2e - g2 - 1
    dd GD
id2: dw 0x7FF
    dd ID
%macro HD 2
hh%1:
%if %2 == 0
    push dword 0
%endif
    push dword %1
    jmp near show
%endmacro
%assign V 0
%rep 32
    %if (V == 8) || (V == 10) || (V == 11) || (V == 12) || (V == 13) || (V == 14) || (V == 17)
    HD V, 1
    %else
    HD V, 0
    %endif
    %assign V V + 1
%endrep
    HD 64, 0
show:                                       ; vector, error code, EIP, CS, flags, ESP, SS, (from virtual mode:) ES, DS, FS, GS
    pushad
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ebp, esp
    mov eax, [ebp + 32]
    or eax, 0xBB000000
    out DATA_PORT, eax                      ; vector
    OUTR [ebp + 36]                         ; error code
    OUTR [ebp + 40]                         ; EIP
    OUTR [ebp + 44]                         ; CS
    mov eax, [ebp + 48]
    and eax, 0x5FFFFF
    out DATA_PORT, eax                      ; flags
    OUTR [ebp + 52]                         ; ESP
    OUTR [ebp + 56]                         ; SS
    mov eax, [ebp + 64]
    shl eax, 16
    mov ax, [ebp + 60]
    out DATA_PORT, eax                      ; DS ES
    mov eax, [ebp + 72]
    shl eax, 16
    mov ax, [ebp + 68]
    out DATA_PORT, eax                      ; GS FS
    OUTR [ebp + 28]                         ; EAX
    jmp [RESUME]
reset:                                      ; the three TSSs, the descriptors, TR
    mov esi, CODE_BASE + g2
    mov edi, GD
    mov ecx, (g2e - g2) / 4
    cld
    rep movsd
    mov edi, TA
    mov ecx, 0xC0
.f: mov eax, edi
    or eax, 0xA5000000
    stosd
    loop .f
%assign k 0
%rep 3
    mov dword [TA + k * 0x100], 0
    mov dword [TA + k * 0x100 + 4], 0x39000 - k * 0x800     ; ESP0, SS0
    mov dword [TA + k * 0x100 + 8], 0x10
    mov dword [TA + k * 0x100 + 0x1C], 0    ; CR3
    mov dword [TA + k * 0x100 + 0x60], 0
    mov dword [TA + k * 0x100 + 0x64], 0x00680000
%assign k k + 1
%endrep
    lgdt [cs:gd2]
    mov ax, 0x18
    ltr ax
    ret
; ---- the leaving code, 32 and 16 bits
go32: mov eax, [ds:WW]
    cmp al, 1
    jb .j
    je .c
    cmp al, 3
    jb .g
    je .i
.j: jmp 0x20:0
.c: call 0x20:0
.g: int 0x42
.i: mov word [TA], 0x20
    mov byte [GD + 0x25], 0x8B
    pushfd
    or dword [esp], 0x4000
    popfd
    iretd
BITS 16
go16: mov eax, [ds:dword WW]
    cmp al, 1
    jb .j
    je .c
    cmp al, 3
    jb .g
    je .i
.j: jmp 0x20:0
.c: call 0x20:0
.g: int 0x42
.i: mov word [dword TA], 0x20
    mov byte [dword GD + 0x25], 0x8B
    pushf
    pop ax
    or ax, 0x4000
    push ax
    popf
    iret
hlp16: iret                                 ; the helper
    jmp short hlp16
BITS 32
hlp32: iretd
    jmp short hlp32
; ---- the actions, in virtual-8086 mode: INT 41h goes to the helper and comes back (the fifth way), the others start behind it
BITS 16
%macro ACT 1
    times (16 - ($ - $$)) & 15 nop
%1: int 0x41
%endmacro
%macro FIN 0
    int 0x40
    hlt
%endmacro
    ACT act0
    db 0x66, 0xE9                           ; a jump beyond 64 KB
    dd 0x12340
    FIN
    ACT act1
    db 0x66, 0xE8                           ; a call
    dd 0x12340
    FIN
    ACT act2
    push dword 0x10000
    db 0x66, 0xC3                           ; a return
    FIN
    ACT act3
    mov ax, [cs:0xFFFF]                     ; the last word of the code segment
    FIN
    ACT act4
    mov al, [cs:0xFFFF]                     ; its last byte
    FIN
    ACT act5
    mov ebx, 0x10000
    mov al, [cs:ebx]
    FIN
    ACT act6
    mov byte [cs:bx + 0x7FF0], 0x5A         ; CS may be written
    mov al, [cs:bx + 0x7FF0]
    FIN
    ACT act7
    mov ebx, 0x10000
    mov al, [ds:ebx]
    FIN
    ACT act8
    mov ebx, 0x10000
    mov al, [es:ebx]
    FIN
    ACT act9
    mov ebx, 0x10000
    mov al, [fs:ebx]
    FIN
    ACT act10
    mov ebx, 0x10000
    mov al, [gs:ebx]
    FIN
    ACT act11
    mov ebx, 0x10000
    mov al, [ss:ebx]
    FIN
    ACT act12
    stc
    db 0x66, 0x0F, 0x82                     ; a conditional jump
    dd 0x12340
    FIN
    ACT act13
    mov ebx, 0x10010
    db 0x66, 0xFF, 0xE3                     ; a jump to a register
    FIN
    ACT act14
    mov ebx, 0x10010
    db 0x66, 0xFF, 0xD3                     ; a call to a register
    FIN
    ACT act15
    nop                                     ; nothing: the closing INT alone
    FIN
    times (12 - ($ - $$)) & 15 nop          ; a16: at FFFCh, the instruction behind the INT crosses FFFFh
act16: int 0x41
    mov ax, 0x1234
    FIN
BITS 32
NACT equ 17
align 4
acts: dd act0 - $$, act1 - $$, act2 - $$, act3 - $$, act4 - $$, act5 - $$, act6 - $$, act7 - $$, act8 - $$, act9 - $$, act10 - $$, act11 - $$, act12 - $$, act13 - $$, act14 - $$, act15 - $$, act16 - $$
sels: dd 0x30, 0x38, 0x40
body:
    mov edi, ID
    mov ecx, 0x200
    xor eax, eax
    rep stosd
%assign V 0
%rep 32
    mov dword [ID + V * 8], 0x80000 | (hh %+ V - $$)
    mov dword [ID + V * 8 + 4], 0x8E00
%assign V V + 1
%endrep
    mov dword [ID + 64 * 8], 0x80000 | (hh64 - $$)
    mov dword [ID + 64 * 8 + 4], 0xEE00
    mov dword [ID + 0x41 * 8], 0x280000     ; 41 a task gate to the helper
    mov dword [ID + 0x41 * 8 + 4], 0xE500
    mov dword [ID + 0x42 * 8], 0x200000     ; 42 a task gate to the virtual-8086 task
    mov dword [ID + 0x42 * 8 + 4], 0xE500
    lidt [cs:id2]
    mov dword [CN], 0
    mov dword [RESUME], nxt - $$
nxt:
    mov esp, 0x38000
    clts
    push dword 2
    popfd
    mov eax, [CN]
    cmp eax, NACT * 30
    jae near done
    inc dword [CN]
    mov esi, eax
    or eax, 0xCA000000
    out DATA_PORT, eax
    call reset
    mov eax, [CN]
    dec eax
    xor edx, edx
    mov ecx, 5
    div ecx
    mov [WW], edx
    xor edx, edx
    mov ecx, 3
    div ecx
    mov [CC], edx
    xor edx, edx
    mov ecx, 2
    div ecx
    mov [OO], edx
    mov [AA], eax
    mov ebx, eax
    mov edi, [CODE_BASE + acts + ebx * 4]   ; the action's place
    imul ecx, edx, 0x9000                   ; its offset
    cmp ebx, 16
    jne .n
    mov ecx, 0xFFFC
.n: lea eax, [edi + CODE_BASE]
    sub eax, ecx
    shr eax, 4
    mov [TB + 0x4C], eax                    ; CS
    cmp dword [WW], 4
    je .f
    add ecx, 2
.f: mov [TB + 0x20], ecx                    ; EIP
    mov dword [TB + 0x24], 0x230C6          ; VM, IOPL 3
    mov dword [TB + 0x34], 0                ; EBX
    mov dword [TB + 0x38], 0xFF0            ; ESP
    mov dword [TB + 0x48], 0x2200           ; ES SS DS FS GS
    mov dword [TB + 0x50], 0x3500
    mov dword [TB + 0x54], 0x2100
    mov dword [TB + 0x58], 0x2300
    mov dword [TB + 0x5C], 0x2400
    mov ebx, [CC]
    mov eax, [CODE_BASE + sels + ebx * 4]
    mov [TH + 0x4C], eax
    mov dword [TH + 0x20], hlp32 - $$
    cmp al, 0x40
    jne .h
    mov dword [TH + 0x20], hlp16 - $$
.h: mov dword [TH + 0x24], 2
    mov dword [TH + 0x38], 0x36000
    mov ecx, 0x10
    mov [TH + 0x48], ecx
    mov [TH + 0x50], ecx
    mov [TH + 0x54], ecx
    mov dword [TH + 0x58], 0x48
    mov dword [TH + 0x5C], 0x48
    cmp dword [WW], 4
    je near .d
    mov cx, 0x48                            ; small data segments are left behind, too
    mov es, cx
    mov fs, cx
    mov gs, cx
    cmp al, 0x40
    je .t
    cmp al, 0x38
    je .m
    jmp 0x30:go32 - $$
.m: jmp 0x38:go32 - $$
.t: jmp 0x40:go16 - $$
.d: jmp 0x20:0
done:

    mov al, 1
    out STATUS_PORT, al
    hlt
