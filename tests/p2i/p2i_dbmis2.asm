; p2i_dbmis2: data breakpoints and the accesses of strings, stacks, x87 instructions and read-modify-writes near them (dbmis, armrmw). The words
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
; ---- the common part of my event programs: own GDT, TSS, one stub for each vector, one handler that prints what it finds
; an event: E0vvssss (vv vector, ssss ESP at the handler's entry), then the top of the stack: three dwords (four when the vector has an error code),
; the arithmetic flags masked out of the EFLAGS; #DB: DR6's low half too. #DB, NMI and INTR go on behind (TF cleared in the frame unless KEEPTF);
; a frame with one dword too many is repaired so that the program goes on. A fault goes to RESUME (ESP = 38000h, level 0).
KEEPTF equ 0x23F00
KEEPDR equ 0x23F04
LOGCX  equ 0x23F08                     ; not 0: each event also prints ECX
TSSA   equ 0x26000
MEMV   equ 0x24000
SELS   equ 0x28                     ; data, base 20000h, limit FFFh
SELK   equ 0x38                     ; stack, base 20000h, limit FFFh
SELN   equ 0x40                     ; not present
SELX   equ 0x48                     ; execute only
SEL3C  equ 0x53
SEL3D  equ 0x5B
    jmp ev_go
align 8
ra_gdt:
    dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10
    DESC LDTB, 0xFFF, 0x82, 0x0             ; 18
    DESC DATA, 0xFFFFF, 0x93, 0xC           ; 20
    DESC 0x20000, 0xFFF, 0x93, 0x4          ; 28 small data
    DESC TSSA, 0x2067, 0x89, 0x0            ; 30 TSS
    DESC 0x20000, 0xFFF, 0x93, 0x4          ; 38 small stack
    DESC DATA, 0xFFFFF, 0x13, 0xC           ; 40 not present
    DESC DATA, 0xFFFFF, 0x99, 0xC           ; 48 execute only
    DESC CODE_BASE, 0xFFFFF, 0xFB, 0xC      ; 50 code, level 3
    DESC 0, 0xFFFFF, 0xF3, 0xC              ; 58 data, level 3
ra_g60: dq 0                                ; 60..98: a program's own
ra_g68: dq 0
ra_g70: dq 0
ra_g78: dq 0
ra_g80: dq 0
ra_g88: dq 0
ra_g90: dq 0
ra_g98: dq 0
ra_gdt_end:
ra_gdtd:
    dw ra_gdt_end - ra_gdt - 1
    dd CODE_BASE + ra_gdt
%macro SETDESC 5                            ; label, base, limit, access byte, flags nibble
    mov dword [CODE_BASE + %1], ((%3) & 0xFFFF) | (((%2) & 0xFFFF) << 16)
    mov dword [CODE_BASE + %1 + 4], (((%2) >> 16) & 0xFF) | ((%4) << 8) | ((((%3) >> 16) & 15) << 16) | ((%5) << 20) | ((%2) & 0xFF000000)
%endmacro
stubs:
%assign V 0
%rep 0x30
    push strict dword V
    jmp strict near evt
%assign V V + 1
%endrep
evt:
    pushad
    mov ebp, esp
    mov eax, [ebp + 32]
    shl eax, 16
    lea ebx, [ebp + 36]
    movzx ebx, bx
    or eax, ebx
    or eax, 0xE0000000
    out DATA_PORT, eax
    mov ecx, [ebp + 32]             ; the vector
    lea esi, [ebp + 36]             ; the frame
    mov eax, 0x00027D00             ; 8, 10-14, 17: an error code
    bt eax, ecx
    jnc .noerr
    mov eax, [ss:esi]
    out DATA_PORT, eax
    add esi, 4
.noerr:
    mov eax, [ss:esi]
    out DATA_PORT, eax
    mov eax, [ss:esi + 4]
    movzx eax, ax
    cmp dword [ss:esi + 4], 0x10000
    jb .cs
    mov eax, [ss:esi + 4]
.cs:
    out DATA_PORT, eax
    mov eax, [ss:esi + 8]
    and eax, 0xFFFFF72A
    out DATA_PORT, eax
    cmp ecx, 1
    jne .nodb
    mov eax, dr6
    and eax, 0xE00F
    mov [ss:0x23F0C], eax
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
    mov eax, dr7                    ; an instruction breakpoint in DR0: RF in the frame, so that it does not come again
    test eax, 0x30000
    jnz .norf
    test dword [ss:0x23F0C], 1
    jz .norf
    or dword [ebp + 44], 0x10000
.norf:
    xor eax, eax
    cmp dword [ss:KEEPDR], 0          ; one #DB ends the breakpoints
    jne .nodb
    mov dr7, eax
.nodb:
    cmp dword [ss:LOGCX], 0
    je .nocx
    mov eax, [ebp + 24]
    out DATA_PORT, eax
.nocx:
    cmp ecx, 1
    je .back
    cmp ecx, 2
    je .back
    cmp ecx, 0x20
    jae .back
    mov esp, ebp                    ; a fault: the registers as they were
    popad
    mov esp, 0x38000
    jmp dword [ss:RESUME]
.back:
    mov eax, [ebp + 40]             ; the CS slot of a right frame
    and eax, 0xFFFC
    cmp eax, 8
    je .ok
    cmp eax, 0x50
    je .ok
    test dword [ebp + 44], 0x20000  ; virtual-8086 mode
    jnz .ok
    popad
    add esp, 8                      ; the vector and the dword too many
    jmp short .tf
.ok:
    popad
    add esp, 4
.tf:
    cmp dword [ss:KEEPTF], 0
    je .clr
    dec dword [ss:KEEPTF]
    jmp short .ret
.clr:
    and dword [ss:esp + 8], ~0x100
.ret:
    iretd
%macro GATET 2                      ; vector, access byte (8E interrupt gate, 8F trap gate)
    mov byte [CODE_BASE + idt + (%1) * 8 + 5], %2
%endmacro
%macro PENDI 0                      ; a hardware interrupt, vector 21h, waits from here on (IF must be 0)
    mov al, 0x21
    out 0xF4, al
    mov al, 1
    out 0xE8, al
%rep 40
    nop
%endrep
%endmacro
ev_go:
    lgdt [cs:ra_gdtd]
    jmp 0x08:.g
.g: mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, 0x38000
    mov ax, SEL3D
    mov fs, ax
    mov gs, ax
    mov edi, TSSA                   ; an empty TSS, its stack, an I/O map of zeros
    mov ecx, 0x800
    xor eax, eax
    cld
    rep stosd
    mov dword [TSSA + 4], 0x37000
    mov dword [TSSA + 8], 0x10
    mov word [TSSA + 0x66], 0x68
    mov ax, 0x30
    ltr ax
    mov ebx, stubs
    mov edi, CODE_BASE + idt
    mov ecx, 0x30
.i: mov [edi], bx
    mov word [edi + 2], 8
    mov word [edi + 4], 0x8E00
    mov eax, ebx
    shr eax, 16
    mov [edi + 6], ax
    add edi, 8
    add ebx, 10
    dec ecx
    jnz .i
    mov dword [ss:KEEPTF], 0
    mov dword [ss:KEEPDR], 0
    mov dword [ss:LOGCX], 0
    mov eax, 1                      ; the bench raises INTR and NMI two clocks behind the OUT
    out 0xEC, eax
    xor eax, eax
    mov dr6, eax
    mov dr7, eax
W equ 0x24100
%macro W1 4+                        ; DR0: address, length code (0 1 3), type (1 writes, 3 both); the instruction
    BEGIN
    mov edx, %1
    mov dr0, edx
    mov edx, 0x00000002 | ((%3) << 16) | ((%2) << 18)
    mov dr7, edx
    mov dword [ss:RESUME], %%n
    %4
%%n:
    nop
    xor edx, edx
    mov dr7, edx
%endmacro
%macro W2 3+                        ; DR0 and DR2: 4 bytes each, reads and writes
    BEGIN
    mov edx, %1
    mov dr0, edx
    mov edx, %2
    mov dr2, edx
    mov edx, 0x0F0F0022
    mov dr7, edx
    mov dword [ss:RESUME], %%n
    %3
%%n:
    nop
    xor edx, edx
    mov dr7, edx
%endmacro
    ; ---- the watched bytes lie in the second dword of the access (1-14)
    W1 W + 4, 0, 3, mov eax, [W + 1]
    W1 W + 4, 0, 3, mov eax, [W + 2]
    W1 W + 4, 3, 3, mov eax, [W + 3]
    W1 W + 6, 0, 3, mov eax, [W + 3]
    W1 W + 4, 1, 1, mov [W + 2], eax
    W1 W + 4, 0, 1, mov [W + 1], eax
    W1 W + 4, 3, 3, mov ax, [W + 3]
    W1 W + 4, 0, 1, mov [W + 3], ax
    W1 W + 4, 3, 1, add dword [W + 3], 1
    W1 W + 4, 3, 1, inc word [W + 3]
    W1 0x25000, 0, 3, mov eax, [0x24FFE]        ; over a page's end
    W1 0x25000, 0, 1, mov [0x24FFD], eax
    W1 W + 4, 1, 3, movzx eax, word [W + 3]
    W1 W + 4, 0, 3, cmp [W + 2], eax
    ; ---- neighbours that must stay: the first dword, bytes beside the access, reads under a watch for writes (15-22)
    W1 W, 3, 3, mov eax, [W + 1]
    W1 W + 3, 0, 1, mov [W + 3], ax
    W1 W + 5, 0, 3, mov eax, [W + 1]            ; none: W+1 to W+4
    W1 W + 7, 0, 3, mov eax, [W + 3]            ; none: W+3 to W+6
    W1 W, 0, 3, mov eax, [W + 1]                ; none
    W1 W + 4, 3, 1, mov eax, [W + 2]            ; none: a read
    W1 W + 5, 0, 3, mov ax, [W + 3]             ; none
    W1 W + 4, 3, 3, mov eax, [W]                ; none
    ; ---- both dwords watched: both bits (23-26)
    W2 W, W + 4, mov eax, [W + 2]
    W2 W, W + 4, mov [W + 1], eax
    W2 W, W + 4, add dword [W + 2], 5
    W2 W, W + 4, mov ax, [W + 3]
    ; ---- stack, strings, far pointers, x87 (27-40)
    mov esp, 0x37FFA
    W1 0x37FF8, 3, 1, push eax
    mov esp, 0x37FFA
    W1 0x37FFC, 3, 3, pop eax
    mov esp, 0x37FFA
    W1 0x37FF8, 3, 1, {call $ + 5}
    mov esp, 0x38000
    mov esi, W + 2
    mov edi, 0x24201
    W1 W + 4, 3, 3, movsd
    mov esi, W
    mov edi, 0x24201
    W1 0x24204, 3, 1, movsd
    mov edi, 0x24203
    W1 0x24204, 0, 1, stosd
    mov dword [W + 2], 0x11223344
    mov word [W + 6], 0
    W1 W + 4, 3, 3, les edi, [W + 1]
    mov ax, 0x10
    mov es, ax
    fninit
    fldz
    W1 W + 4, 0, 3, fadd dword [W + 1]
    W1 W + 4, 3, 1, fst dword [W + 2]
    W1 W, 3, 3, fld qword [W + 2]
    W1 W + 4, 3, 3, fld qword [W + 2]
    W1 W + 8, 3, 3, fld qword [W + 2]
    W1 W + 8, 3, 1, fst qword [W + 1]
    W1 W + 12, 3, 1, fstp tword [W + 3]
    W1 W + 4, 3, 1, fnstcw [W + 3]

    mov al, 1
    out STATUS_PORT, al
    hlt
