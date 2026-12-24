; p2i_sbrlim3: real mode: 55 other instructions across the end of the code segment leave everything as it was (sbrlim, firstlim). The words demanded
; are a real Intel processor's (i5, /dev/kvm).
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
; lv25_c2 (reader 25): real mode, made by pm47/lv/25/gen/rm.sh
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
    mov [cs:rm_save], eax                    ; (real mode: CS may be written)
    mov eax, [esp]
    PR 0xE00D0000
    movzx eax, word [esp]
    out DATA_PORT, eax                       ; IP image
    movzx eax, word [esp + 4]
    out DATA_PORT, eax                       ; FLAGS image
    PR [cs:rm_save]
    PR ebx
    PR ecx
    PR edx
    PR esp
    PR ebp
    PR esi
    PR edi
    PR cr0
    PR cr2
    PR cr3
    PR dr0
    PR dr1
    PR dr2
    PR dr3
    PR dr6
    PR dr7
    mov ax, ds
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    PR [ds:0x0F00]
    PR [es:0x0F00]
    push cs
    pop ds
    o32 sgdt [rm_tab]
    o32 sidt [rm_tab + 6]
    PR [rm_tab]
    PR [rm_tab + 4]
    PR [rm_tab + 8]
    jmp rm_h9
rm_save: dd 0
rm_tab: dd 0, 0, 0
rm_h9:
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
    mov ax, 0x2000
    mov ds, ax
    mov dword [0x0F00], 0x20002000
    mov dword [0x0100], 0x28002800
    mov dword [0x0104], 0x00012345
    mov ax, 0x2800
    mov ds, ax
    mov dword [0x0F00], 0x28002800
    mov ax, 0x2000
    mov ds, ax
    mov es, ax
    mov ax, 0x2400
    mov ss, ax
    mov esp, 0x0E00
    mov eax, 0xFFFF0FF0
    mov dr6, eax
    mov eax, 0x00000400
    mov dr7, eax
    mov dword [ss:0x0E00], 0x28002800
    mov dword [ss:0x0E04], 0x28002800
    mov eax, cr0
    mov ecx, eax
    xor ecx, 2                               ; CR0 with MP the other way
    mov ebx, 0x0100
    mov edx, 0x000000E8
    mov ebp, 0x55555555
    mov esi, 0x0200
    mov edi, 0x0300
    push word 0x0002
    popf
    mov eax, 0x00030D55
%endmacro
%assign K 0
%macro ONE 1+
    %assign K K + 1
    PR 0xCA000000 + K
    AT 1, %1
%endmacro
    xor eax, eax
    mov cr2, eax
    mov dr0, eax
    mov dr1, eax
    mov dr2, eax
    mov dr3, eax
    ONE 0x0F, 0x22, 0xD0                     ; 1 MOV CR2,EAX
    ONE 0x0F, 0x22, 0xD8                     ; 2 MOV CR3,EAX
    ONE 0x0F, 0x22, 0xC1                     ; 3 MOV CR0,ECX
    ONE 0x0F, 0x23, 0xC0                     ; 4 MOV DR0,EAX
    ONE 0x0F, 0x23, 0xC8                     ; 5 MOV DR1,EAX
    ONE 0x0F, 0x23, 0xD0                     ; 6 MOV DR2,EAX
    ONE 0x0F, 0x23, 0xD8                     ; 7 MOV DR3,EAX
    ONE 0x0F, 0x23, 0xF2                     ; 8 MOV DR6,EDX
    ONE 0x0F, 0x23, 0xFA                     ; 9 MOV DR7,EDX
    ONE 0x0F, 0x01, 0x17                     ; A LGDT [BX]
    ONE 0x0F, 0x01, 0x1F                     ; B LIDT [BX]
    ONE 0x0F, 0x01, 0xF1                     ; C LMSW CX
    ONE 0x0F, 0x06                           ; D CLTS
    ONE 0x66, 0xFB                           ; E STI
    ONE 0x66, 0xFD                           ; F STD
    ONE 0x66, 0xF9                           ; 10 STC
    ONE 0x66, 0xF5                           ; 11 CMC
    ONE 0x66, 0x9E                           ; 12 SAHF
    ONE 0x66, 0x9D                           ; 13 POPFD
    ONE 0x66, 0x9C                           ; 14 PUSHFD
    ONE 0x66, 0x60                           ; 15 PUSHAD
    ONE 0x66, 0x61                           ; 16 POPAD
    ONE 0x66, 0x06                           ; 17 PUSH ES
    ONE 0x66, 0x99                           ; 18 CDQ
    ONE 0x66, 0x98                           ; 19 CWDE
    ONE 0x66, 0xD7                           ; 1A XLAT
    ONE 0x66, 0xAD                           ; 1B LODSD
    ONE 0x66, 0xAB                           ; 1C STOSD
    ONE 0x66, 0xA5                           ; 1D MOVSD
    ONE 0xF3, 0xAB                           ; 1E REP STOSW
    ONE 0x66, 0xC9                           ; 1F LEAVE
    ONE 0xC8, 0x08, 0x00, 0x00               ; 20 ENTER 8,0
    ONE 0xCD, 0x21                           ; 21 INT 21h
    ONE 0xE2, 0x10                           ; 22 LOOP
    ONE 0xE8, 0x10, 0x00                     ; 23 CALL
    ONE 0xEB, 0x10                           ; 24 JMP
    ONE 0x0F, 0xC8                           ; 25 BSWAP EAX
    ONE 0x0F, 0xA2                           ; 26 CPUID
    ONE 0x0F, 0x01, 0xE0                     ; 27 SMSW AX
    ONE 0x0F, 0x20, 0xC3                     ; 28 MOV EBX,CR0
    ONE 0x8C, 0xE3                           ; 29 MOV BX,FS
    ONE 0x8E, 0xD8                           ; 2A MOV DS,AX (claim 3)
    ONE 0x66, 0xCF                           ; 2B IRETD
    ONE 0x66, 0xF4                           ; 2C HLT
    ONE 0xD5, 0x0A                           ; 2D AAD
    ONE 0xD4, 0x0A                           ; 2E AAM
    ONE 0x66, 0x27                           ; 2F DAA
    ONE 0x0F, 0xB2, 0x27                     ; 30 LSS SP,[BX]
    ONE 0x87, 0xD9                           ; 31 XCHG CX,BX
    ONE 0x0F, 0xA5, 0xD8                     ; 32 SHLD AX,BX,CL
    ONE 0xF7, 0xE3                           ; 33 MUL BX
    ONE 0x85, 0xDB                           ; 34 TEST BX,BX
    ONE 0x2B, 0xC1                           ; 35 SUB AX,CX
    ONE 0x66, 0x41                           ; 36 INC ECX
    ONE 0xD1, 0xE8                           ; 37 SHR AX,1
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
