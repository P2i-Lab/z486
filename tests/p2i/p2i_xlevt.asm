; p2i_xlevt: what comes at the boundary behind a near transfer beyond the limit: a single step, an absent page, a breakpoint, INTR (xlevt). The words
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
; events at the boundary behind a near transfer beyond the limit: single step, absent page of the target, instruction breakpoint, INTR behind STI
; the common part: ra_lim.inc's (own GDT, TSS, a stub for each vector). An event prints E0vvssss (vector, SP at the handler's entry), its error code if it has one,
; EIP, CS, EFLAGS, DR6 for a #DB, ECX, and with LOGCX = 2 the eight registers EAX ECX EDX EBX ESP EBP ESI EDI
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
    cmp dword [ss:LOGCX], 1
    je .nocx
    push ecx
    mov ecx, 7
.regs:
    mov eax, [ebp + ecx * 4]
    out DATA_PORT, eax
    dec ecx
    jns .regs
    pop ecx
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
    cmp eax, 0x68
    jb .bad
    cmp eax, 0x98
    jbe .ok
.bad:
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

JEV  equ 0x23F20                    ; the event: 1 TF, 2 the page 41000h absent, 4 an instruction breakpoint at BPA, 8 a data breakpoint at BPA, 10h INTR waits, STI in
JOFF equ 0x23F24                    ;  front, 20h NMI after NDEL clocks, 40h INTR after NDEL clocks (IF = 1), 80h level 3
JSEL equ 0x23F28
JCX  equ 0x23F2C
BPA  equ 0x23F30
NDEL equ 0x23F34
JESP equ 0x23F38
PTE41 equ PTAB + 0x41 * 4
    jmp strict near rn_e
run:
    mov ebp, [ss:JEV]
    mov ebx, [ss:JOFF]
    test ebp, 2
    jz .a
    and dword [ss:PTE41], ~1
    invlpg [ss:0x41000]
.a: test ebp, 12
    jz .b
    mov eax, [ss:BPA]
    mov dr0, eax
    mov eax, 0x00000402
    test ebp, 8
    jz .a1
    or eax, 0x000F0000
.a1: mov dr7, eax
.b: mov esp, 0x38000
    test ebp, 0x80
    jz .b1
    push dword 0x5B
    push dword [ss:JESP]
.b1: mov edx, 2
    test ebp, 0x80
    jz .b2
    or edx, 0x3000                          ; level 3 may use STI
.b2:
    test ebp, 1
    jz .c
    or edx, 0x100
.c: test ebp, 0x10
    jz .d
    PENDI
    dec ebx
    mov byte [ss:ebx + 0x40000], 0xFB       ; STI
.d: test ebp, 0x40
    jz .e
    or edx, 0x200
.e: push edx
    push dword [ss:JSEL]
    push ebx
    test ebp, 0x60
    jz .f
    mov eax, [ss:NDEL]
    out 0xEC, eax
    mov al, 0x21
    out 0xF4, al
    mov al, 2
    test ebp, 0x20
    jnz .e1
    mov al, 1
.e1: out 0xE8, al
.f: mov ecx, [ss:JCX]
    mov eax, 0x1000
    mov ebx, 0x0FFF
    mov edx, 0x33333333
    mov ebp, 0x20500
    mov esi, 0x20600
    mov edi, 0x20700
    iretd
clean:                              ; everything as before; what waits comes now
    cmp dword [ss:LOGCX], 3
    jne near .n3
    mov ax, 0x10
    mov ds, ax
    mov ax, fs                      ; the selectors, CR0, DR0, DR7, GDTR's and IDTR's bases, the operands
    shl eax, 16
    mov ax, es
    out DATA_PORT, eax
    mov eax, cr0
    out DATA_PORT, eax
    mov eax, dr0
    out DATA_PORT, eax
    mov eax, dr7
    or eax, 0x400                   ; (bit 10 reads 0 here, 1 on the i5: another matter)
    out DATA_PORT, eax
    sgdt [ss:0x20800]
    mov eax, [ss:0x20802]
    out DATA_PORT, eax
    sidt [ss:0x20800]
    mov eax, [ss:0x20802]
    out DATA_PORT, eax
    mov ebx, 0x205F0
.m: mov eax, [ss:ebx]
    out DATA_PORT, eax
    add ebx, 4
    cmp ebx, 0x20610
    jb .m
    mov eax, [ss:0x20700]
    out DATA_PORT, eax
    mov dword [ss:0x205F8], 0x11111111
    mov dword [ss:0x205FC], 0x22222222
    mov dword [ss:0x20600], 0x44444444
    mov dword [ss:0x20604], 0x00100010
    mov dword [ss:0x20700], 0x55555555
    lgdt [cs:ra_gdtd]
    lidt [cs:idt_desc]
    mov eax, 0x80000011
    mov cr0, eax
    xor eax, eax
    mov dr0, eax
.n3: mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov eax, dr6                    ; a refused transfer leaves no trace in DR6 nor in CR2
    and eax, 0xE00F
    out DATA_PORT, eax
    mov eax, cr2
    out DATA_PORT, eax
    xor eax, eax
    mov dr7, eax
    mov dr6, eax
    mov [ss:KEEPDR], eax
    mov [ss:KEEPTF], eax
    or dword [ss:PTE41], 1
    invlpg [ss:0x41000]
    times 60 nop
    sti
    nop
    nop
    cli
    mov eax, 1
    out 0xEC, eax
    mov eax, 0xCC
    out DATA_PORT, eax
    ret
rn_e:
    SETDESC ra_g68, 0x40000, 0x0FFF, 0x9B, 0x4      ; 32-bit code, 4 KB
    SETDESC ra_g70, 0x40000, 0x0FFF, 0x9B, 0x0      ; 16-bit code, 4 KB
    SETDESC ra_g78, 0x40000, 0x0FFF, 0xFB, 0x4      ; the same at level 3
    SETDESC ra_g80, 0x40000, 0x0FFF, 0x9F, 0x4      ; conforming
    mov dword [ss:LOGCX], 1
    mov dword [ss:JESP], 0x36000
    mov eax, 0x90909090
    mov edi, 0x40000
    mov ecx, 0x800
    cld
    rep stosd
    or dword [PTAB + 0x36 * 4], 7   ; user pages: the outer stack, the code and its neighbour, the operands
    or dword [PTAB + 0x35 * 4], 7
    or dword [PTAB + 0x40 * 4], 7
    or dword [PTAB + 0x41 * 4], 7
    or dword [PTAB + 0x20 * 4], 7
    or dword [PTAB + 0x24 * 4], 7
    mov eax, cr3
    or dword [eax], 7
    mov cr3, eax
    mov dword [0x24000], 0x1000
    mov dword [0x24004], 0x68
    mov dword [0x24010], 0x1000
    mov dword [0x24014], 0x70
%macro E 5+                         ; the event, selector, offset of the fragment, ECX; the fragment (its bytes are copied there), UD2 behind it
    BEGIN
    mov dword [ss:RESUME], %%n
    mov esi, CODE_BASE + %%s
    mov edi, 0x40000 + %3
    mov ecx, %%e - %%s
    cld
    rep movsb
    mov dword [ss:JOFF], %3
    mov dword [ss:JSEL], %2
    mov dword [ss:JCX], %4
    mov dword [ss:JEV], %1
    jmp strict near run
%%s: %5
    db 0x0F, 0x0B
%%e:
%%n: call clean
%endmacro
    mov dword [ss:BPA], 0x41000
    ; ---- nothing
    E 0, 0x68, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32
    E 0, 0x68, 0xFE0, 3, db 0xEB, 0x1E   ; JMP short
    E 0, 0x68, 0x100, 3, db 0x85, 0xE4, 0x0F, 0x85, 0xF8, 0x0E, 0, 0   ; JNZ near
    E 0, 0x68, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32
    E 0, 0x68, 0x100, 3, jmp eax   ; JMP EAX
    E 0, 0x68, 0x100, 3, call eax   ; CALL EAX
    E 0, 0x68, 0x100, 3, jmp [ss:0x24000]   ; JMP [m]
    E 0, 0x68, 0x100, 3, call [ss:0x24000]   ; CALL [m]
    E 0, 0x68, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET
    E 0, 0x68, 0x100, 3, db 0x50, 0xC2, 8, 0   ; PUSH EAX, RET 8
    E 0, 0x68, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 0, 0x68, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE
    E 0, 0x68, 0xFE0, 0, db 0xE3, 0x1E   ; JECXZ
    E 0, 0x70, 0x100, 3, db 0xE9, 0xFD, 0x0E   ; JMP rel16
    E 0, 0x70, 0x100, 3, db 0x66, 0xE9, 0xFA, 0x0E, 0, 0   ; 66h JMP rel32
    E 0, 0x70, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 0, 0x70, 0x100, 3, db 0xE8, 0xFD, 0x0E   ; CALL rel16
    E 0, 0x70, 0x100, 3, db 0xFF, 0xE0   ; JMP AX
    E 0, 0x70, 0x100, 3, db 0x50, 0xC3   ; PUSH AX, RET
    ; ---- a single step
    E 1, 0x68, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32
    E 1, 0x68, 0xFE0, 3, db 0xEB, 0x1E   ; JMP short
    E 1, 0x68, 0x100, 3, db 0x85, 0xE4, 0x0F, 0x85, 0xF8, 0x0E, 0, 0   ; JNZ near
    E 1, 0x68, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32
    E 1, 0x68, 0x100, 3, jmp eax   ; JMP EAX
    E 1, 0x68, 0x100, 3, call eax   ; CALL EAX
    E 1, 0x68, 0x100, 3, jmp [ss:0x24000]   ; JMP [m]
    E 1, 0x68, 0x100, 3, call [ss:0x24000]   ; CALL [m]
    E 1, 0x68, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET
    E 1, 0x68, 0x100, 3, db 0x50, 0xC2, 8, 0   ; PUSH EAX, RET 8
    E 1, 0x68, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 1, 0x68, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE
    E 1, 0x68, 0xFE0, 0, db 0xE3, 0x1E   ; JECXZ
    E 1, 0x70, 0x100, 3, db 0xE9, 0xFD, 0x0E   ; JMP rel16
    E 1, 0x70, 0x100, 3, db 0x66, 0xE9, 0xFA, 0x0E, 0, 0   ; 66h JMP rel32
    E 1, 0x70, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 1, 0x70, 0x100, 3, db 0xE8, 0xFD, 0x0E   ; CALL rel16
    E 1, 0x70, 0x100, 3, db 0xFF, 0xE0   ; JMP AX
    E 1, 0x70, 0x100, 3, db 0x50, 0xC3   ; PUSH AX, RET
    ; ---- an absent page
    E 2, 0x68, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32
    E 2, 0x68, 0xFE0, 3, db 0xEB, 0x1E   ; JMP short
    E 2, 0x68, 0x100, 3, db 0x85, 0xE4, 0x0F, 0x85, 0xF8, 0x0E, 0, 0   ; JNZ near
    E 2, 0x68, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32
    E 2, 0x68, 0x100, 3, jmp eax   ; JMP EAX
    E 2, 0x68, 0x100, 3, call eax   ; CALL EAX
    E 2, 0x68, 0x100, 3, jmp [ss:0x24000]   ; JMP [m]
    E 2, 0x68, 0x100, 3, call [ss:0x24000]   ; CALL [m]
    E 2, 0x68, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET
    E 2, 0x68, 0x100, 3, db 0x50, 0xC2, 8, 0   ; PUSH EAX, RET 8
    E 2, 0x68, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 2, 0x68, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE
    E 2, 0x68, 0xFE0, 0, db 0xE3, 0x1E   ; JECXZ
    E 2, 0x70, 0x100, 3, db 0xE9, 0xFD, 0x0E   ; JMP rel16
    E 2, 0x70, 0x100, 3, db 0x66, 0xE9, 0xFA, 0x0E, 0, 0   ; 66h JMP rel32
    E 2, 0x70, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 2, 0x70, 0x100, 3, db 0xE8, 0xFD, 0x0E   ; CALL rel16
    E 2, 0x70, 0x100, 3, db 0xFF, 0xE0   ; JMP AX
    E 2, 0x70, 0x100, 3, db 0x50, 0xC3   ; PUSH AX, RET
    ; ---- a single step and an absent page
    E 3, 0x68, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32
    E 3, 0x68, 0xFE0, 3, db 0xEB, 0x1E   ; JMP short
    E 3, 0x68, 0x100, 3, db 0x85, 0xE4, 0x0F, 0x85, 0xF8, 0x0E, 0, 0   ; JNZ near
    E 3, 0x68, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32
    E 3, 0x68, 0x100, 3, jmp eax   ; JMP EAX
    E 3, 0x68, 0x100, 3, call eax   ; CALL EAX
    E 3, 0x68, 0x100, 3, jmp [ss:0x24000]   ; JMP [m]
    E 3, 0x68, 0x100, 3, call [ss:0x24000]   ; CALL [m]
    E 3, 0x68, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET
    E 3, 0x68, 0x100, 3, db 0x50, 0xC2, 8, 0   ; PUSH EAX, RET 8
    E 3, 0x68, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 3, 0x68, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE
    E 3, 0x68, 0xFE0, 0, db 0xE3, 0x1E   ; JECXZ
    E 3, 0x70, 0x100, 3, db 0xE9, 0xFD, 0x0E   ; JMP rel16
    E 3, 0x70, 0x100, 3, db 0x66, 0xE9, 0xFA, 0x0E, 0, 0   ; 66h JMP rel32
    E 3, 0x70, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 3, 0x70, 0x100, 3, db 0xE8, 0xFD, 0x0E   ; CALL rel16
    E 3, 0x70, 0x100, 3, db 0xFF, 0xE0   ; JMP AX
    E 3, 0x70, 0x100, 3, db 0x50, 0xC3   ; PUSH AX, RET
    ; ---- an instruction breakpoint
    E 4, 0x68, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32
    E 4, 0x68, 0xFE0, 3, db 0xEB, 0x1E   ; JMP short
    E 4, 0x68, 0x100, 3, db 0x85, 0xE4, 0x0F, 0x85, 0xF8, 0x0E, 0, 0   ; JNZ near
    E 4, 0x68, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32
    E 4, 0x68, 0x100, 3, jmp eax   ; JMP EAX
    E 4, 0x68, 0x100, 3, call eax   ; CALL EAX
    E 4, 0x68, 0x100, 3, jmp [ss:0x24000]   ; JMP [m]
    E 4, 0x68, 0x100, 3, call [ss:0x24000]   ; CALL [m]
    E 4, 0x68, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET
    E 4, 0x68, 0x100, 3, db 0x50, 0xC2, 8, 0   ; PUSH EAX, RET 8
    E 4, 0x68, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 4, 0x68, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE
    E 4, 0x68, 0xFE0, 0, db 0xE3, 0x1E   ; JECXZ
    E 4, 0x70, 0x100, 3, db 0xE9, 0xFD, 0x0E   ; JMP rel16
    E 4, 0x70, 0x100, 3, db 0x66, 0xE9, 0xFA, 0x0E, 0, 0   ; 66h JMP rel32
    E 4, 0x70, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 4, 0x70, 0x100, 3, db 0xE8, 0xFD, 0x0E   ; CALL rel16
    E 4, 0x70, 0x100, 3, db 0xFF, 0xE0   ; JMP AX
    E 4, 0x70, 0x100, 3, db 0x50, 0xC3   ; PUSH AX, RET
    ; ---- an instruction breakpoint and an absent page
    E 6, 0x68, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32
    E 6, 0x68, 0xFE0, 3, db 0xEB, 0x1E   ; JMP short
    E 6, 0x68, 0x100, 3, db 0x85, 0xE4, 0x0F, 0x85, 0xF8, 0x0E, 0, 0   ; JNZ near
    E 6, 0x68, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32
    E 6, 0x68, 0x100, 3, jmp eax   ; JMP EAX
    E 6, 0x68, 0x100, 3, call eax   ; CALL EAX
    E 6, 0x68, 0x100, 3, jmp [ss:0x24000]   ; JMP [m]
    E 6, 0x68, 0x100, 3, call [ss:0x24000]   ; CALL [m]
    E 6, 0x68, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET
    E 6, 0x68, 0x100, 3, db 0x50, 0xC2, 8, 0   ; PUSH EAX, RET 8
    E 6, 0x68, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 6, 0x68, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE
    E 6, 0x68, 0xFE0, 0, db 0xE3, 0x1E   ; JECXZ
    E 6, 0x70, 0x100, 3, db 0xE9, 0xFD, 0x0E   ; JMP rel16
    E 6, 0x70, 0x100, 3, db 0x66, 0xE9, 0xFA, 0x0E, 0, 0   ; 66h JMP rel32
    E 6, 0x70, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 6, 0x70, 0x100, 3, db 0xE8, 0xFD, 0x0E   ; CALL rel16
    E 6, 0x70, 0x100, 3, db 0xFF, 0xE0   ; JMP AX
    E 6, 0x70, 0x100, 3, db 0x50, 0xC3   ; PUSH AX, RET
    ; ---- an instruction breakpoint and a single step
    E 5, 0x68, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32
    E 5, 0x68, 0xFE0, 3, db 0xEB, 0x1E   ; JMP short
    E 5, 0x68, 0x100, 3, db 0x85, 0xE4, 0x0F, 0x85, 0xF8, 0x0E, 0, 0   ; JNZ near
    E 5, 0x68, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32
    E 5, 0x68, 0x100, 3, jmp eax   ; JMP EAX
    E 5, 0x68, 0x100, 3, call eax   ; CALL EAX
    E 5, 0x68, 0x100, 3, jmp [ss:0x24000]   ; JMP [m]
    E 5, 0x68, 0x100, 3, call [ss:0x24000]   ; CALL [m]
    E 5, 0x68, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET
    E 5, 0x68, 0x100, 3, db 0x50, 0xC2, 8, 0   ; PUSH EAX, RET 8
    E 5, 0x68, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 5, 0x68, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE
    E 5, 0x68, 0xFE0, 0, db 0xE3, 0x1E   ; JECXZ
    E 5, 0x70, 0x100, 3, db 0xE9, 0xFD, 0x0E   ; JMP rel16
    E 5, 0x70, 0x100, 3, db 0x66, 0xE9, 0xFA, 0x0E, 0, 0   ; 66h JMP rel32
    E 5, 0x70, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 5, 0x70, 0x100, 3, db 0xE8, 0xFD, 0x0E   ; CALL rel16
    E 5, 0x70, 0x100, 3, db 0xFF, 0xE0   ; JMP AX
    E 5, 0x70, 0x100, 3, db 0x50, 0xC3   ; PUSH AX, RET
    ; ---- INTR
    E 16, 0x68, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32
    E 16, 0x68, 0xFE0, 3, db 0xEB, 0x1E   ; JMP short
    E 16, 0x68, 0x100, 3, db 0x85, 0xE4, 0x0F, 0x85, 0xF8, 0x0E, 0, 0   ; JNZ near
    E 16, 0x68, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32
    E 16, 0x68, 0x100, 3, jmp eax   ; JMP EAX
    E 16, 0x68, 0x100, 3, call eax   ; CALL EAX
    E 16, 0x68, 0x100, 3, jmp [ss:0x24000]   ; JMP [m]
    E 16, 0x68, 0x100, 3, call [ss:0x24000]   ; CALL [m]
    E 16, 0x68, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET
    E 16, 0x68, 0x100, 3, db 0x50, 0xC2, 8, 0   ; PUSH EAX, RET 8
    E 16, 0x68, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 16, 0x68, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE
    E 16, 0x68, 0xFE0, 0, db 0xE3, 0x1E   ; JECXZ
    E 16, 0x70, 0x100, 3, db 0xE9, 0xFD, 0x0E   ; JMP rel16
    E 16, 0x70, 0x100, 3, db 0x66, 0xE9, 0xFA, 0x0E, 0, 0   ; 66h JMP rel32
    E 16, 0x70, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 16, 0x70, 0x100, 3, db 0xE8, 0xFD, 0x0E   ; CALL rel16
    E 16, 0x70, 0x100, 3, db 0xFF, 0xE0   ; JMP AX
    E 16, 0x70, 0x100, 3, db 0x50, 0xC3   ; PUSH AX, RET
    ; ---- INTR and an absent page
    E 18, 0x68, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32
    E 18, 0x68, 0xFE0, 3, db 0xEB, 0x1E   ; JMP short
    E 18, 0x68, 0x100, 3, db 0x85, 0xE4, 0x0F, 0x85, 0xF8, 0x0E, 0, 0   ; JNZ near
    E 18, 0x68, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32
    E 18, 0x68, 0x100, 3, jmp eax   ; JMP EAX
    E 18, 0x68, 0x100, 3, call eax   ; CALL EAX
    E 18, 0x68, 0x100, 3, jmp [ss:0x24000]   ; JMP [m]
    E 18, 0x68, 0x100, 3, call [ss:0x24000]   ; CALL [m]
    E 18, 0x68, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET
    E 18, 0x68, 0x100, 3, db 0x50, 0xC2, 8, 0   ; PUSH EAX, RET 8
    E 18, 0x68, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 18, 0x68, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE
    E 18, 0x68, 0xFE0, 0, db 0xE3, 0x1E   ; JECXZ
    E 18, 0x70, 0x100, 3, db 0xE9, 0xFD, 0x0E   ; JMP rel16
    E 18, 0x70, 0x100, 3, db 0x66, 0xE9, 0xFA, 0x0E, 0, 0   ; 66h JMP rel32
    E 18, 0x70, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 18, 0x70, 0x100, 3, db 0xE8, 0xFD, 0x0E   ; CALL rel16
    E 18, 0x70, 0x100, 3, db 0xFF, 0xE0   ; JMP AX
    E 18, 0x70, 0x100, 3, db 0x50, 0xC3   ; PUSH AX, RET
    ; ---- INTR and an instruction breakpoint
    E 20, 0x68, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32
    E 20, 0x68, 0xFE0, 3, db 0xEB, 0x1E   ; JMP short
    E 20, 0x68, 0x100, 3, db 0x85, 0xE4, 0x0F, 0x85, 0xF8, 0x0E, 0, 0   ; JNZ near
    E 20, 0x68, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32
    E 20, 0x68, 0x100, 3, jmp eax   ; JMP EAX
    E 20, 0x68, 0x100, 3, call eax   ; CALL EAX
    E 20, 0x68, 0x100, 3, jmp [ss:0x24000]   ; JMP [m]
    E 20, 0x68, 0x100, 3, call [ss:0x24000]   ; CALL [m]
    E 20, 0x68, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET
    E 20, 0x68, 0x100, 3, db 0x50, 0xC2, 8, 0   ; PUSH EAX, RET 8
    E 20, 0x68, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 20, 0x68, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE
    E 20, 0x68, 0xFE0, 0, db 0xE3, 0x1E   ; JECXZ
    E 20, 0x70, 0x100, 3, db 0xE9, 0xFD, 0x0E   ; JMP rel16
    E 20, 0x70, 0x100, 3, db 0x66, 0xE9, 0xFA, 0x0E, 0, 0   ; 66h JMP rel32
    E 20, 0x70, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP
    E 20, 0x70, 0x100, 3, db 0xE8, 0xFD, 0x0E   ; CALL rel16
    E 20, 0x70, 0x100, 3, db 0xFF, 0xE0   ; JMP AX
    E 20, 0x70, 0x100, 3, db 0x50, 0xC3   ; PUSH AX, RET
    ; ---- level 3
    mov dword [0x24004], 0x7B
    E 128, 0x7B, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32, nothing
    E 128, 0x7B, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32, nothing
    E 128, 0x7B, 0x100, 3, call [ss:0x24000]   ; CALL [m], nothing
    E 128, 0x7B, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET, nothing
    E 128, 0x7B, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP, nothing
    E 128, 0x7B, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE, nothing
    E 129, 0x7B, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32, a single step
    E 129, 0x7B, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32, a single step
    E 129, 0x7B, 0x100, 3, call [ss:0x24000]   ; CALL [m], a single step
    E 129, 0x7B, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET, a single step
    E 129, 0x7B, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP, a single step
    E 129, 0x7B, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE, a single step
    E 130, 0x7B, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32, an absent page
    E 130, 0x7B, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32, an absent page
    E 130, 0x7B, 0x100, 3, call [ss:0x24000]   ; CALL [m], an absent page
    E 130, 0x7B, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET, an absent page
    E 130, 0x7B, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP, an absent page
    E 130, 0x7B, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE, an absent page
    E 131, 0x7B, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32, a single step and an absent page
    E 131, 0x7B, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32, a single step and an absent page
    E 131, 0x7B, 0x100, 3, call [ss:0x24000]   ; CALL [m], a single step and an absent page
    E 131, 0x7B, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET, a single step and an absent page
    E 131, 0x7B, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP, a single step and an absent page
    E 131, 0x7B, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE, a single step and an absent page
    E 132, 0x7B, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32, an instruction breakpoint
    E 132, 0x7B, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32, an instruction breakpoint
    E 132, 0x7B, 0x100, 3, call [ss:0x24000]   ; CALL [m], an instruction breakpoint
    E 132, 0x7B, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET, an instruction breakpoint
    E 132, 0x7B, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP, an instruction breakpoint
    E 132, 0x7B, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE, an instruction breakpoint
    E 134, 0x7B, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32, an instruction breakpoint and an absent page
    E 134, 0x7B, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32, an instruction breakpoint and an absent page
    E 134, 0x7B, 0x100, 3, call [ss:0x24000]   ; CALL [m], an instruction breakpoint and an absent page
    E 134, 0x7B, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET, an instruction breakpoint and an absent page
    E 134, 0x7B, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP, an instruction breakpoint and an absent page
    E 134, 0x7B, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE, an instruction breakpoint and an absent page
    E 133, 0x7B, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32, an instruction breakpoint and a single step
    E 133, 0x7B, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32, an instruction breakpoint and a single step
    E 133, 0x7B, 0x100, 3, call [ss:0x24000]   ; CALL [m], an instruction breakpoint and a single step
    E 133, 0x7B, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET, an instruction breakpoint and a single step
    E 133, 0x7B, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP, an instruction breakpoint and a single step
    E 133, 0x7B, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE, an instruction breakpoint and a single step
    E 144, 0x7B, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32, INTR
    E 144, 0x7B, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32, INTR
    E 144, 0x7B, 0x100, 3, call [ss:0x24000]   ; CALL [m], INTR
    E 144, 0x7B, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET, INTR
    E 144, 0x7B, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP, INTR
    E 144, 0x7B, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE, INTR
    E 146, 0x7B, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32, INTR and an absent page
    E 146, 0x7B, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32, INTR and an absent page
    E 146, 0x7B, 0x100, 3, call [ss:0x24000]   ; CALL [m], INTR and an absent page
    E 146, 0x7B, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET, INTR and an absent page
    E 146, 0x7B, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP, INTR and an absent page
    E 146, 0x7B, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE, INTR and an absent page
    E 148, 0x7B, 0x100, 3, db 0xE9, 0xFB, 0x0E, 0, 0   ; JMP rel32, INTR and an instruction breakpoint
    E 148, 0x7B, 0x100, 3, db 0xE8, 0xFB, 0x0E, 0, 0   ; CALL rel32, INTR and an instruction breakpoint
    E 148, 0x7B, 0x100, 3, call [ss:0x24000]   ; CALL [m], INTR and an instruction breakpoint
    E 148, 0x7B, 0x100, 3, db 0x50, 0xC3   ; PUSH EAX, RET, INTR and an instruction breakpoint
    E 148, 0x7B, 0xFE0, 3, db 0xE2, 0x1E   ; LOOP, INTR and an instruction breakpoint
    E 148, 0x7B, 0xFE0, 3, db 0xE0, 0x1E   ; LOOPNE, INTR and an instruction breakpoint

    mov al, 1
    out STATUS_PORT, al
    hlt
