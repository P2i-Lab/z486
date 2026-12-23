; p2i_fartail2: real and virtual-8086 mode, far transfers with a 32-bit offset beyond the limit: the frame holds the instruction's own CS (fartail).
; The words demanded are a real Intel processor's (i5, /dev/kvm).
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
; REAL MODE and VIRTUAL-8086 MODE (the second half): far transfers with a 32-bit offset beyond the code segment's limit: RETF, RETF n, IRETD, far JMP
; and CALL (direct and through memory), INT with a bad vector offset; and the near ones for comparison
; port E4: CA0000nn, then vector << 16 | IP - start, CS << 16 | FLAGS of the frame, ESP (pushed frame's place + 6), SS << 16 | DS,
; the four words the stack pointer pointed at
    mov dword [CODE_BASE + gdt + 0x28], 0x0000FFFF        ; 28: 16-bit code, this program
    mov dword [CODE_BASE + gdt + 0x2C], 0x00009B01
    mov dword [CODE_BASE + gdt + 0x40], 0x0000FFFF        ; 40: 16-bit data, limit FFFFh
    mov dword [CODE_BASE + gdt + 0x44], 0x00009300
    mov edi, 0x2E000
    xor ecx, ecx
.v: lea eax, [ecx * 4 + ecx + hhs - $$]
    or eax, 0x10000000
    stosd
    inc ecx
    cmp ecx, 0x100
    jb .v
    jmp 0x28:p16
BITS 16
p16:
    mov ax, 0x40
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    and eax, 0xFFFFFFFE
    mov cr0, eax
    jmp 0x1000:go
hhs:
%assign V 0
%rep 256
    db 0xE8
    dw hcom0 - ($ + 2)
    nop
    nop
%assign V V + 1
%endrep
idr: dw 0x3FF
    dd 0x2E000
vsp: dw 0
vst: dw 0
hcom0:
    mov [cs:sv], eax
    pop ax
    mov [cs:sv + 4], ds
    mov [cs:sv + 8], esp
    mov [cs:sv + 12], ss
    mov cx, 0x1000
    mov ds, cx
    sub ax, hhs + 3
    mov cl, 5
    div cl
    mov bp, sp
    movzx eax, al
    shl eax, 16
    mov ax, [bp]
    sub ax, 0x10
    out DATA_PORT, eax
    mov eax, [bp + 2]                       ; CS, FLAGS
    rol eax, 16
    out DATA_PORT, eax
    mov eax, [sv + 8]
    add eax, 6
    out DATA_PORT, eax
    mov ax, [sv + 12]
    shl eax, 16
    mov ax, [sv + 4]
    out DATA_PORT, eax
    mov ax, 0x2000
    mov es, ax
    mov eax, [es:0x8000]
    out DATA_PORT, eax
    mov eax, [es:0x7FFC]
    out DATA_PORT, eax
    mov ax, 0x1000
    mov ss, ax
    mov sp, [vsp]
    ret
sv: times 4 dd 0
%macro RC 2+                                ; flags, the instruction (bytes)
    BEGIN
    push word .b%%x - .a%%x
    mov si, .a%%x
    mov dx, %1
    jmp short .c%%x
.a%%x:
    %2
.b%%x:
.c%%x:
    pop cx
    call one
%endmacro
one:
    mov [vsp], sp
    mov ax, 0x3000
    mov es, ax
    mov di, 0x10
    cld
    rep movsb
    mov al, 0x90
    mov cx, 8
    rep stosb
    mov ax, 0x2000
    mov es, ax
    mov dword [es:0x7FFC], 0x5C5C5C5C
    mov dword [es:0x8000], 0x00010018       ; a return address beyond FFFFh
    mov dword [es:0x8004], 0x20002F01
    mov dword [es:0x8008], 0x20000002
    mov dword [es:0x800C], 0x5D5D5D5D
    mov dword [es:0x820], 0x00010018
    mov dword [es:0x824], 0x00002F01
    mov dword [es:0x7FFA], 0x30000010
    mov [es:0x7FFE], dx
    mov eax, 0x00010018
    mov fs, [cs:seg2]
    mov gs, [cs:seg2]
    mov ds, [cs:seg2]
    mov ss, [cs:seg2]
    mov esp, 0x7FFA
    iret
seg2: dw 0x2000
go:
    mov ax, 0x1000
    mov ds, ax
    mov ss, ax
    mov esp, 0xF000
    lidt [idr]
%macro BIG 1                                ; the flags
    RC %1, db 0x66, 0xCB                    ; RETF
    RC %1, db 0x66, 0xCA, 8, 0              ; RETF 8
    RC %1, db 0x66, 0xCF                    ; IRETD
    RC %1, db 0x66, 0xEA, 0x18, 0, 1, 0, 1, 0x2F     ; JMP FAR
    RC %1, db 0x66, 0x9A, 0x18, 0, 1, 0, 1, 0x2F     ; CALL FAR
    RC %1, db 0x66, 0xFF, 0x2E, 0x20, 0x08  ; JMP FAR [0820]
    RC %1, db 0x66, 0xFF, 0x1E, 0x20, 0x08  ; CALL FAR [0820]
    RC %1, db 0x66, 0xC3                    ; RET
    RC %1, db 0x66, 0xFF, 0x26, 0x20, 0x08  ; JMP [0820]
    RC %1, db 0x66, 0xFF, 0xD0              ; CALL EAX
    RC %1, db 0x66, 0xE9, 0, 0, 1, 0        ; JMP rel32
    RC %1, db 0x90, 0xCC
%endmacro
    BIG 2
    BIG 0x102
BITS 32

    mov al, 1
    out STATUS_PORT, al
    hlt
