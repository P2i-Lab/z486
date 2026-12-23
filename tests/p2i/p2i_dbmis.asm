; p2i_dbmis: data breakpoints of one, two and four bytes around operands of every size and place in the double word (dbmis). The words demanded are a
; real Intel processor's (i5, /dev/kvm).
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
    jmp be_go
dbq:                                ; #DB, quietly: a mark
    push eax
    mov dword [ss:0x23F40], 1
    xor eax, eax
    mov dr6, eax
    pop eax
    iretd
wtab:                               ; the watched places: offset, length code (1, 2 or 4 bytes)
    db 0, 0, 1, 0, 2, 0, 3, 0, 4, 0, 5, 0, 6, 0, 7, 0
    db 0, 1, 2, 1, 4, 1, 6, 1, 0, 3, 4, 3
wtab_e:
b3: mov ax, 0x10                    ; INT 23h at level 3: back to level 0
    mov ds, ax
    mov es, ax
    mov esp, [ss:0x23F44]
    jmp dword [ss:0x23F48]
%macro U3 2+                        ; ESP - EBX, the instruction, at level 3 (the frames go to another stack)
    mov dword [ss:0x23F48], %%r
    lea eax, [ebx + %1]
    push dword SEL3D
    push eax
    push dword 2
    push dword SEL3C
    push dword %%s
    iretd
%%s:
    %2
    nop
    nop
    int 0x23
%%r:
%endmacro
be_go:
    mov eax, b3
    mov [CODE_BASE + idt + 0x23 * 8], ax
    mov byte [CODE_BASE + idt + 0x23 * 8 + 5], 0xEE
    mov eax, dbq
    mov [CODE_BASE + idt + 8], ax
    mov edi, W - 32
    mov ecx, 32
    xor eax, eax
    cld
    rep stosd
%macro AC 3                         ; the access' first byte (offset from W), its size, the instruction with EBX = its address; a bit for each watched
    BEGIN                           ; place, 1 where #DB came; then the bits that must be 1
    xor esi, esi                    ; the place
    xor ebp, ebp                    ; the bits
%%l:
    movzx edx, byte [CODE_BASE + wtab + esi * 2]
    add edx, W
    mov dr0, edx
    movzx edx, byte [CODE_BASE + wtab + esi * 2 + 1]
    shl edx, 18
    or edx, 0x00030002
    mov dword [ss:0x23F40], 0
    mov ebx, W + %1
    mov [ss:0x23F44], esp
    xor eax, eax
    mov ecx, 1
    mov dr7, edx
    nop
    %3
    nop
    nop
    xor edx, edx
    mov dr7, edx
    mov esp, [ss:0x23F44]
    mov edx, [ss:0x23F40]
    push ecx
    mov ecx, esi
    shl edx, cl
    pop ecx
    or ebp, edx
    inc esi
    cmp esi, (wtab_e - wtab) / 2
    jb %%l
    OUTR ebp
%assign B 0
%assign N 0
%rep (wtab_e - wtab) / 2
%if N < 8
%assign LO N
%assign HI N + 1
%elif N < 12
%assign LO (N - 8) * 2
%assign HI LO + 2
%else
%assign LO (N - 12) * 4
%assign HI LO + 4
%endif
%if (LO < (%1) + (%2)) && (HI > (%1))
%assign B B | (1 << N)
%endif
%assign N N + 1
%endrep
    mov eax, B
    out DATA_PORT, eax
%endmacro
    ; ---- reads (1-12)
    AC 0, 1, {mov al, [ebx]}
    AC 1, 1, {mov al, [ebx]}
    AC 3, 1, {mov al, [ebx]}
    AC 0, 2, {mov ax, [ebx]}
    AC 1, 2, {mov ax, [ebx]}
    AC 2, 2, {mov ax, [ebx]}
    AC 3, 2, {mov ax, [ebx]}
    AC 0, 4, {mov eax, [ebx]}
    AC 1, 4, {mov eax, [ebx]}
    AC 2, 4, {mov eax, [ebx]}
    AC 3, 4, {mov eax, [ebx]}
    AC 4, 4, {mov eax, [ebx]}
    ; ---- writes (13-20)
    AC 0, 4, {mov [ebx], eax}
    AC 1, 4, {mov [ebx], eax}
    AC 2, 4, {mov [ebx], eax}
    AC 3, 4, {mov [ebx], eax}
    AC 1, 2, {mov [ebx], ax}
    AC 3, 2, {mov [ebx], ax}
    AC 1, 1, {mov [ebx], al}
    AC 2, 1, {mov byte [ebx], 5}
    ; ---- read-modify-write (21-26)
    AC 1, 4, {inc dword [ebx]}
    AC 2, 4, {add [ebx], eax}
    AC 3, 4, {add dword [ebx], 5}
    AC 3, 2, {inc word [ebx]}
    AC 1, 2, {xchg [ebx], ax}
    AC 1, 4, {xadd [ebx], ecx}
    ; ---- operations with a memory operand (27-30)
    AC 1, 4, {add eax, [ebx]}
    AC 3, 4, {cmp eax, [ebx]}
    AC 3, 2, {movzx eax, word [ebx]}
    AC 1, 4, {imul eax, [ebx]}
    ; ---- the stack (31-36)
    AC 0, 4, {U3 4, push eax}
    AC 1, 4, {U3 4, push eax}
    AC 2, 4, {U3 4, push eax}
    AC 3, 4, {U3 4, push eax}
    AC 1, 4, {U3 0, pop eax}
    AC 2, 4, {U3 0, pop eax}
    AC 3, 4, {U3 0, pop eax}
    AC 1, 2, {U3 0, o16 pop ax}
    AC 3, 2, {U3 2, o16 push ax}
    ; ---- strings (37-40)
%macro LO1 0
    push esi
    mov esi, ebx
    lodsd
    pop esi
%endmacro
%macro ST1 0
    mov edi, ebx
    stosd
%endmacro
    AC 1, 4, LO1
    AC 3, 4, LO1
    AC 1, 4, ST1
    AC 2, 4, ST1
    ; ---- x87 (41-48)
%macro FL 1+
    %1
    fninit
%endmacro
    AC 1, 4, {FL fld dword [ebx]}
    AC 3, 2, {FL fild word [ebx]}
    AC 0, 8, {FL fld qword [ebx]}
    AC 1, 8, {FL fld qword [ebx]}
    AC -3, 8, {FL fld qword [ebx]}
    AC -7, 10, {FL fld tword [ebx]}
%macro FS 1+
    fldz
    %1
    fninit
%endmacro
    AC 1, 4, {FS fstp dword [ebx]}
    AC 2, 8, {FS fstp qword [ebx]}
    AC 3, 2, {FS fistp word [ebx]}
    AC 1, 2, {FL fnstcw [ebx]}
    ; ---- a far pointer (51), BOUND (52), BT (53)
    AC 1, 4, {bt dword [ebx], 1}

    mov al, 1
    out STATUS_PORT, al
    hlt
