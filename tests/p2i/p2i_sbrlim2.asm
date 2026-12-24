; p2i_sbrlim2: real mode: 13 loads of a segment register across the end of the code segment (sbrlim). The words demanded are a real Intel processor's
; (i5, /dev/kvm).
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
; lv25_c1 (reader 25): real mode, made by pm47/lv/25/gen/rm.sh
; Segments: CS = 1000h (this text), the code under test lies at 3000h:xxxx, operands in 2000h, stack 0:7E00. IVT at 2E000h: all vectors go to rm_h13
%macro PR 1                                  ; print a dword
    mov eax, %1
    out DATA_PORT, eax
%endmacro
    jmp near rm_start
align 4
rm_idt:  dw 0x3FF
         dd 0x2E000
rm_idt0: dw 0x3FF
         dd 0
rm_res:  dw 0
BITS 16
rm_h13:
    mov bp, sp                               ; prints: IP image; DS ES FS GS SS as [seg:0F00]; the selectors; what stands at the old and at the new stack
    push word [bp]
    PR 0xE00D0000
    pop ax
    movzx eax, ax
    out DATA_PORT, eax
    PR [ds:0x0F00]
    PR [es:0x0F00]
    PR [fs:0x0F00]
    PR [gs:0x0F00]
    PR [ss:0x0F00]
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov ax, fs
    shl eax, 16
    mov ax, gs
    out DATA_PORT, eax
    mov ax, ss
    shl eax, 16
    mov ax, sp
    out DATA_PORT, eax
    mov ax, 0x2400
    mov ds, ax
    PR [0x0DFA]                              ; the frame of exception 13: at 2400:0DFA
    mov ax, 0x2800
    mov ds, ax
    PR [0x0DFA]                              ;   or at 2800:0DFA
    jmp word [cs:rm_res]
; bytes of the instruction in front of the segment's end, the bytes: they run from 3000:(10000h - n - 2), behind two NOP
%macro AT 2+
    mov ax, 0x1000
    mov ds, ax
    mov word [rm_res], %%nx
    mov si, %%by
    mov ax, 0x3F00
    mov es, ax
    mov di, 0x1000 - (%1) - 2
    mov cx, %%nx - %%by
    cld
    rep movsb
    SETREG
    jmp 0x3000:(0x10000 - (%1) - 2)
%%by: db 0x90, 0x90
    db %2
    db 0x90, 0x90, 0x90, 0x90
%%nx:
%endmacro
BITS 32
rm_start:
    mov dword [CODE_BASE + gdt + 0x28], 0x0000FFFF
    mov dword [CODE_BASE + gdt + 0x2C], 0x00009B01
    mov dword [CODE_BASE + gdt + 0x40], 0x0000FFFF
    mov dword [CODE_BASE + gdt + 0x44], 0x00009300
    mov edi, 0x2E000
    mov ecx, 0x100
    mov eax, 0x10000000 + (rm_h13 - $$)
    cld
    rep stosd
    jmp dword 0x28:rm_16
BITS 16
rm_16:
    mov ax, 0x40
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    jmp short $ + 2
    and eax, 0x7FFFFFD0                      ; no PE, MP, EM, TS, NE
    mov cr0, eax
    jmp 0x1000:rm_go
rm_go:
    xor ax, ax
    mov ss, ax
    mov esp, 0x7E00
    mov ax, 0x1000
    mov ds, ax
    mov es, ax
    o32 lidt [rm_idt]
    fninit
%macro SETREG 0
    xor ax, ax
    mov ds, ax
    mov dword [0x7000], 0
    mov ax, 0x2400
    mov ds, ax
    mov dword [0x0DFA], 0xAAAAAAAA
    mov dword [0x0F00], 0x24002400
    mov dword [0x0E00], 0x28002800
    mov ax, 0x2800
    mov ds, ax
    mov dword [0x0DFA], 0xBBBBBBBB
    mov dword [0x0F00], 0x28002800
    mov ax, 0x2000
    mov ds, ax
    mov dword [0x0F00], 0x20002000
    mov dword [0x0100], 0x28002800
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ax, 0x2400
    mov ss, ax
    mov sp, 0x0E00
    mov si, 0x0100
    mov ax, 0x2800
    mov bx, ax
    mov cx, ax
    mov dx, ax
%endmacro
%assign K 0
%macro ONE 2+
    %assign K K + 1
    PR 0xCA000000 + K
    AT %1, %2
%endmacro
    ONE 1, 0x8E, 0xC3                        ; MOV ES,BX
    ONE 1, 0x8E, 0xD8                        ; MOV DS,AX
    ONE 1, 0x8E, 0xE1                        ; MOV FS,CX
    ONE 1, 0x8E, 0xEA                        ; MOV GS,DX
    ONE 1, 0x8E, 0xD2                        ; MOV SS,DX
    ONE 2, 0x66, 0x3E, 0x8E, 0xC1            ; 66 DS: MOV ES,CX, two bytes beyond
    ONE 0x100, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x3E, 0x8E, 0xE8   ; MOV GS,AX of 16 bytes
    ONE 1, 0x8E, 0x04                        ; MOV ES,[SI]
    ONE 1, 0x66, 0x07                        ; POP ES
    ONE 1, 0x0F, 0xA1                        ; POP FS
    ONE 1, 0xC4, 0x04                        ; LES AX,[SI]
    ONE 1, 0x66, 0x1F                        ; POP DS
    ONE 1, 0x66, 0x17                        ; POP SS
    PR 0xCAFFFFFF
    jmp near rm_end
rm_end:
    xor ax, ax
    mov ss, ax
    mov esp, 0x7E00
    mov eax, cr0
    or eax, 1
    mov cr0, eax
    jmp dword 0x08:rm_back
BITS 32
rm_back:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x30000

    mov al, 1
    out STATUS_PORT, al
    hlt
