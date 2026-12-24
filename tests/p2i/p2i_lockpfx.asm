; p2i_lockpfx: LOCK and the other prefixes in every order, 1 to 16 bytes, before forms that take LOCK and forms that do not (entflat). The words
; demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in cases 13b 13c 13d (hexadecimal): flags and results that Intel leaves
; undefined.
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
; lv13_a: LOCK and the other prefixes in every order, 1 to 16 bytes, before forms that take LOCK (memory) and forms that do not (registers above all: decoder.sv entflat)
; Words of a case: the fault if there is one (FA0000vv, its error code, CR2), then ECX, EBX, EDX, the two dwords at [ESI], the flags (without AF where it is undefined)
    jmp near lk_go
LKM equ 0x21000
lk_in:
    mov dword [LKM], 0x11223344
    mov dword [LKM + 4], 0x55667788
    mov ecx, 0x00000013
    mov edx, 0x0A0B0C0D
    mov ebx, 0x71E2D3C4
    mov esi, LKM
    mov edi, LKM + 0x100
    mov ax, 0x20
    mov gs, ax
    fninit
    fld1
    fld1
    mov eax, 0x11223344
    cmp eax, 0x11223345
    ret
lk_out:
    pushfd
    pop ebp
    and ebp, 0x8D5
    cld
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, ebx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, [ss:LKM]
    out DATA_PORT, eax
    mov eax, [ss:LKM + 4]
    out DATA_PORT, eax
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    ret
%macro LKF 1
    mov eax, ebp
    and eax, %1
    out DATA_PORT, eax
%endmacro
lk_go:
    BEGIN
    mov dword [ss:RESUME], .n0
    call lk_in
    db 0xF0, 0x00, 0xD9
.n0:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n1
    call lk_in
    db 0xF0, 0x01, 0xD9
.n1:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n2
    call lk_in
    db 0xF0, 0x02, 0xD9
.n2:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n3
    call lk_in
    db 0xF0, 0x03, 0xD9
.n3:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n4
    call lk_in
    db 0xF0, 0x08, 0xD9
.n4:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n5
    call lk_in
    db 0xF0, 0x09, 0xD9
.n5:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n6
    call lk_in
    db 0xF0, 0x10, 0xD9
.n6:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n7
    call lk_in
    db 0xF0, 0x11, 0xD9
.n7:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n8
    call lk_in
    db 0xF0, 0x18, 0xD9
.n8:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n9
    call lk_in
    db 0xF0, 0x19, 0xD9
.n9:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n10
    call lk_in
    db 0xF0, 0x20, 0xD9
.n10:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n11
    call lk_in
    db 0xF0, 0x21, 0xD9
.n11:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n12
    call lk_in
    db 0xF0, 0x28, 0xD9
.n12:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n13
    call lk_in
    db 0xF0, 0x29, 0xD9
.n13:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n14
    call lk_in
    db 0xF0, 0x30, 0xD9
.n14:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n15
    call lk_in
    db 0xF0, 0x31, 0xD9
.n15:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n16
    call lk_in
    db 0xF0, 0x38, 0xD9
.n16:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n17
    call lk_in
    db 0xF0, 0x39, 0xD9
.n17:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n18
    call lk_in
    db 0xF0, 0x80, 0xC1, 0x05
.n18:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n19
    call lk_in
    db 0xF0, 0x81, 0xC1, 0x05, 0x00, 0x01, 0x00
.n19:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n20
    call lk_in
    db 0xF0, 0x83, 0xC1, 0x05
.n20:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n21
    call lk_in
    db 0xF0, 0x80, 0xC9, 0x05
.n21:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n22
    call lk_in
    db 0xF0, 0x81, 0xC9, 0x05, 0x00, 0x01, 0x00
.n22:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n23
    call lk_in
    db 0xF0, 0x83, 0xC9, 0x05
.n23:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n24
    call lk_in
    db 0xF0, 0x80, 0xD1, 0x05
.n24:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n25
    call lk_in
    db 0xF0, 0x81, 0xD1, 0x05, 0x00, 0x01, 0x00
.n25:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n26
    call lk_in
    db 0xF0, 0x83, 0xD1, 0x05
.n26:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n27
    call lk_in
    db 0xF0, 0x80, 0xD9, 0x05
.n27:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n28
    call lk_in
    db 0xF0, 0x81, 0xD9, 0x05, 0x00, 0x01, 0x00
.n28:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n29
    call lk_in
    db 0xF0, 0x83, 0xD9, 0x05
.n29:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n30
    call lk_in
    db 0xF0, 0x80, 0xE1, 0x05
.n30:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n31
    call lk_in
    db 0xF0, 0x81, 0xE1, 0x05, 0x00, 0x01, 0x00
.n31:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n32
    call lk_in
    db 0xF0, 0x83, 0xE1, 0x05
.n32:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n33
    call lk_in
    db 0xF0, 0x80, 0xE9, 0x05
.n33:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n34
    call lk_in
    db 0xF0, 0x81, 0xE9, 0x05, 0x00, 0x01, 0x00
.n34:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n35
    call lk_in
    db 0xF0, 0x83, 0xE9, 0x05
.n35:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n36
    call lk_in
    db 0xF0, 0x80, 0xF1, 0x05
.n36:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n37
    call lk_in
    db 0xF0, 0x81, 0xF1, 0x05, 0x00, 0x01, 0x00
.n37:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n38
    call lk_in
    db 0xF0, 0x83, 0xF1, 0x05
.n38:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n39
    call lk_in
    db 0xF0, 0x80, 0xF9, 0x05
.n39:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n40
    call lk_in
    db 0xF0, 0x81, 0xF9, 0x05, 0x00, 0x01, 0x00
.n40:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n41
    call lk_in
    db 0xF0, 0x83, 0xF9, 0x05
.n41:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n42
    call lk_in
    db 0xF0, 0xF6, 0xD1
.n42:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n43
    call lk_in
    db 0xF0, 0xF7, 0xD1
.n43:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n44
    call lk_in
    db 0xF0, 0xF6, 0xD9
.n44:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n45
    call lk_in
    db 0xF0, 0xF7, 0xD9
.n45:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n46
    call lk_in
    db 0xF0, 0xFE, 0xC1
.n46:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n47
    call lk_in
    db 0xF0, 0xFF, 0xC1
.n47:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n48
    call lk_in
    db 0xF0, 0xFE, 0xC9
.n48:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n49
    call lk_in
    db 0xF0, 0xFF, 0xC9
.n49:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n50
    call lk_in
    db 0xF0, 0x86, 0xD9
.n50:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n51
    call lk_in
    db 0xF0, 0x87, 0xD9
.n51:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n52
    call lk_in
    db 0xF0, 0x0F, 0xAB, 0xD9
.n52:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n53
    call lk_in
    db 0xF0, 0x0F, 0xB3, 0xD9
.n53:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n54
    call lk_in
    db 0xF0, 0x0F, 0xBB, 0xD9
.n54:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n55
    call lk_in
    db 0xF0, 0x0F, 0xB0, 0xD9
.n55:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n56
    call lk_in
    db 0xF0, 0x0F, 0xB1, 0xD9
.n56:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n57
    call lk_in
    db 0xF0, 0x0F, 0xC0, 0xD9
.n57:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n58
    call lk_in
    db 0xF0, 0x0F, 0xC1, 0xD9
.n58:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n59
    call lk_in
    db 0xF0, 0x0F, 0xA3, 0xD9
.n59:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n60
    call lk_in
    db 0xF0, 0x0F, 0xBA, 0xE1, 0x05
.n60:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n61
    call lk_in
    db 0xF0, 0x0F, 0xBA, 0xE9, 0x05
.n61:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n62
    call lk_in
    db 0xF0, 0x0F, 0xBA, 0xF1, 0x05
.n62:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n63
    call lk_in
    db 0xF0, 0x0F, 0xBA, 0xF9, 0x05
.n63:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n64
    call lk_in
    db 0xF0, 0x00, 0x1E
.n64:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n65
    call lk_in
    db 0xF0, 0x01, 0x1E
.n65:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n66
    call lk_in
    db 0xF0, 0x08, 0x1E
.n66:
    mov esp, 0x38000
    call lk_out
    LKF 0x8C5
    BEGIN
    mov dword [ss:RESUME], .n67
    call lk_in
    db 0xF0, 0x09, 0x1E
.n67:
    mov esp, 0x38000
    call lk_out
    LKF 0x8C5
    BEGIN
    mov dword [ss:RESUME], .n68
    call lk_in
    db 0xF0, 0x10, 0x1E
.n68:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n69
    call lk_in
    db 0xF0, 0x11, 0x1E
.n69:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n70
    call lk_in
    db 0xF0, 0x18, 0x1E
.n70:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n71
    call lk_in
    db 0xF0, 0x19, 0x1E
.n71:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n72
    call lk_in
    db 0xF0, 0x20, 0x1E
.n72:
    mov esp, 0x38000
    call lk_out
    LKF 0x8C5
    BEGIN
    mov dword [ss:RESUME], .n73
    call lk_in
    db 0xF0, 0x21, 0x1E
.n73:
    mov esp, 0x38000
    call lk_out
    LKF 0x8C5
    BEGIN
    mov dword [ss:RESUME], .n74
    call lk_in
    db 0xF0, 0x28, 0x1E
.n74:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n75
    call lk_in
    db 0xF0, 0x29, 0x1E
.n75:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n76
    call lk_in
    db 0xF0, 0x30, 0x1E
.n76:
    mov esp, 0x38000
    call lk_out
    LKF 0x8C5
    BEGIN
    mov dword [ss:RESUME], .n77
    call lk_in
    db 0xF0, 0x31, 0x1E
.n77:
    mov esp, 0x38000
    call lk_out
    LKF 0x8C5
    BEGIN
    mov dword [ss:RESUME], .n78
    call lk_in
    db 0xF0, 0x80, 0x06, 0x05
.n78:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n79
    call lk_in
    db 0xF0, 0x81, 0x06, 0x05, 0x00, 0x01, 0x00
.n79:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n80
    call lk_in
    db 0xF0, 0x83, 0x06, 0xF5
.n80:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n81
    call lk_in
    db 0xF0, 0x80, 0x0E, 0x05
.n81:
    mov esp, 0x38000
    call lk_out
    LKF 0x8C5
    BEGIN
    mov dword [ss:RESUME], .n82
    call lk_in
    db 0xF0, 0x81, 0x0E, 0x05, 0x00, 0x01, 0x00
.n82:
    mov esp, 0x38000
    call lk_out
    LKF 0x8C5
    BEGIN
    mov dword [ss:RESUME], .n83
    call lk_in
    db 0xF0, 0x83, 0x0E, 0xF5
.n83:
    mov esp, 0x38000
    call lk_out
    LKF 0x8C5
    BEGIN
    mov dword [ss:RESUME], .n84
    call lk_in
    db 0xF0, 0x80, 0x16, 0x05
.n84:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n85
    call lk_in
    db 0xF0, 0x81, 0x16, 0x05, 0x00, 0x01, 0x00
.n85:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n86
    call lk_in
    db 0xF0, 0x83, 0x16, 0xF5
.n86:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n87
    call lk_in
    db 0xF0, 0x80, 0x1E, 0x05
.n87:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n88
    call lk_in
    db 0xF0, 0x81, 0x1E, 0x05, 0x00, 0x01, 0x00
.n88:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n89
    call lk_in
    db 0xF0, 0x83, 0x1E, 0xF5
.n89:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n90
    call lk_in
    db 0xF0, 0x80, 0x26, 0x05
.n90:
    mov esp, 0x38000
    call lk_out
    LKF 0x8C5
    BEGIN
    mov dword [ss:RESUME], .n91
    call lk_in
    db 0xF0, 0x81, 0x26, 0x05, 0x00, 0x01, 0x00
.n91:
    mov esp, 0x38000
    call lk_out
    LKF 0x8C5
    BEGIN
    mov dword [ss:RESUME], .n92
    call lk_in
    db 0xF0, 0x83, 0x26, 0xF5
.n92:
    mov esp, 0x38000
    call lk_out
    LKF 0x8C5
    BEGIN
    mov dword [ss:RESUME], .n93
    call lk_in
    db 0xF0, 0x80, 0x2E, 0x05
.n93:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n94
    call lk_in
    db 0xF0, 0x81, 0x2E, 0x05, 0x00, 0x01, 0x00
.n94:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n95
    call lk_in
    db 0xF0, 0x83, 0x2E, 0xF5
.n95:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n96
    call lk_in
    db 0xF0, 0x80, 0x36, 0x05
.n96:
    mov esp, 0x38000
    call lk_out
    LKF 0x8C5
    BEGIN
    mov dword [ss:RESUME], .n97
    call lk_in
    db 0xF0, 0x81, 0x36, 0x05, 0x00, 0x01, 0x00
.n97:
    mov esp, 0x38000
    call lk_out
    LKF 0x8C5
    BEGIN
    mov dword [ss:RESUME], .n98
    call lk_in
    db 0xF0, 0x83, 0x36, 0xF5
.n98:
    mov esp, 0x38000
    call lk_out
    LKF 0x8C5
    BEGIN
    mov dword [ss:RESUME], .n99
    call lk_in
    db 0xF0, 0xF6, 0x16
.n99:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n100
    call lk_in
    db 0xF0, 0xF7, 0x16
.n100:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n101
    call lk_in
    db 0xF0, 0xF6, 0x1E
.n101:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n102
    call lk_in
    db 0xF0, 0xF7, 0x1E
.n102:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n103
    call lk_in
    db 0xF0, 0xFE, 0x06
.n103:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n104
    call lk_in
    db 0xF0, 0xFF, 0x06
.n104:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n105
    call lk_in
    db 0xF0, 0xFE, 0x0E
.n105:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n106
    call lk_in
    db 0xF0, 0xFF, 0x0E
.n106:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n107
    call lk_in
    db 0xF0, 0x86, 0x1E
.n107:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n108
    call lk_in
    db 0xF0, 0x87, 0x1E
.n108:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n109
    call lk_in
    db 0xF0, 0x0F, 0xB0, 0x1E
.n109:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n110
    call lk_in
    db 0xF0, 0x0F, 0xB1, 0x1E
.n110:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n111
    call lk_in
    db 0xF0, 0x0F, 0xC0, 0x1E
.n111:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n112
    call lk_in
    db 0xF0, 0x0F, 0xC1, 0x1E
.n112:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n113
    call lk_in
    db 0xF0, 0x0F, 0xAB, 0x0E
.n113:
    mov esp, 0x38000
    call lk_out
    LKF 0x001
    BEGIN
    mov dword [ss:RESUME], .n114
    call lk_in
    db 0xF0, 0x0F, 0xB3, 0x0E
.n114:
    mov esp, 0x38000
    call lk_out
    LKF 0x001
    BEGIN
    mov dword [ss:RESUME], .n115
    call lk_in
    db 0xF0, 0x0F, 0xBB, 0x0E
.n115:
    mov esp, 0x38000
    call lk_out
    LKF 0x001
    BEGIN
    mov dword [ss:RESUME], .n116
    call lk_in
    db 0xF0, 0x0F, 0xBA, 0x2E, 0x05
.n116:
    mov esp, 0x38000
    call lk_out
    LKF 0x001
    BEGIN
    mov dword [ss:RESUME], .n117
    call lk_in
    db 0xF0, 0x0F, 0xBA, 0x36, 0x05
.n117:
    mov esp, 0x38000
    call lk_out
    LKF 0x001
    BEGIN
    mov dword [ss:RESUME], .n118
    call lk_in
    db 0xF0, 0x0F, 0xBA, 0x3E, 0x05
.n118:
    mov esp, 0x38000
    call lk_out
    LKF 0x001
    BEGIN
    mov dword [ss:RESUME], .n119
    call lk_in
    db 0xF0, 0x39, 0x1E
.n119:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n120
    call lk_in
    db 0xF0, 0x3B, 0x1E
.n120:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n121
    call lk_in
    db 0xF0, 0x03, 0x1E
.n121:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n122
    call lk_in
    db 0xF0, 0x8B, 0x1E
.n122:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n123
    call lk_in
    db 0xF0, 0x89, 0x1E
.n123:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n124
    call lk_in
    db 0xF0, 0x80, 0x3E, 0x05
.n124:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n125
    call lk_in
    db 0xF0, 0x83, 0x3E, 0x05
.n125:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n126
    call lk_in
    db 0xF0, 0xF6, 0x06, 0x05
.n126:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n127
    call lk_in
    db 0xF0, 0xF7, 0x26
.n127:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n128
    call lk_in
    db 0xF0, 0xFF, 0x36
.n128:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n129
    call lk_in
    db 0xF0, 0xC1, 0x26, 0x02
.n129:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n130
    call lk_in
    db 0xF0, 0xD1, 0x26
.n130:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n131
    call lk_in
    db 0xF0, 0xD3, 0x26
.n131:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n132
    call lk_in
    db 0xF0, 0x0F, 0xA3, 0x0E
.n132:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n133
    call lk_in
    db 0xF0, 0x0F, 0xBA, 0x26, 0x05
.n133:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n134
    call lk_in
    db 0xF0, 0x0F, 0xB6, 0x1E
.n134:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n135
    call lk_in
    db 0xF0, 0x0F, 0xA5, 0x1E
.n135:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n136
    call lk_in
    db 0xF0, 0xC7, 0x06, 0x01, 0x02, 0x03, 0x04
.n136:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n137
    call lk_in
    db 0xF0, 0xC6, 0x06, 0x01
.n137:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n138
    call lk_in
    db 0xF0, 0x8D, 0x1E
.n138:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n139
    call lk_in
    db 0xF0, 0xC4, 0x1E
.n139:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n140
    call lk_in
    db 0xF0, 0x8E, 0x06
.n140:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n141
    call lk_in
    db 0xF0, 0x8C, 0x06
.n141:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n142
    call lk_in
    db 0xF0, 0xD8, 0x06
.n142:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n143
    call lk_in
    db 0xF0, 0xD9, 0x06
.n143:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n144
    call lk_in
    db 0xF0, 0xD9, 0x1E
.n144:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n145
    call lk_in
    db 0xF0, 0xDD, 0x06
.n145:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n146
    call lk_in
    db 0xF0, 0xDF, 0x2E
.n146:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n147
    call lk_in
    db 0xF0, 0xDD, 0x1E
.n147:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n148
    call lk_in
    db 0xF0, 0x90
.n148:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n149
    call lk_in
    db 0xF0, 0x40
.n149:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n150
    call lk_in
    db 0xF0, 0x4B
.n150:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n151
    call lk_in
    db 0xF0, 0xA4
.n151:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n152
    call lk_in
    db 0xF0, 0xAB
.n152:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n153
    call lk_in
    db 0xF0, 0xE2, 0x00
.n153:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n154
    call lk_in
    db 0xF0, 0xE3, 0x00
.n154:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n155
    call lk_in
    db 0xF0, 0xEB, 0x00
.n155:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n156
    call lk_in
    db 0xF0, 0x74, 0x00
.n156:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n157
    call lk_in
    db 0xF0, 0x0F, 0x84, 0x00, 0x00, 0x00, 0x00
.n157:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n158
    call lk_in
    db 0xF0, 0xCC
.n158:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n159
    call lk_in
    db 0xF0, 0x9B
.n159:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n160
    call lk_in
    db 0xF0, 0x60
.n160:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n161
    call lk_in
    db 0xF0, 0x61
.n161:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n162
    call lk_in
    db 0xF0, 0x0F, 0xC8
.n162:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n163
    call lk_in
    db 0xF0, 0x0F, 0x09
.n163:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n164
    call lk_in
    db 0xF0, 0x0F, 0x08
.n164:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n165
    call lk_in
    db 0xF0, 0x98
.n165:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n166
    call lk_in
    db 0xF0, 0x0F, 0xA0
.n166:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n167
    call lk_in
    db 0xF0, 0x0F, 0xA1
.n167:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n168
    call lk_in
    db 0xF0, 0x1E
.n168:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n169
    call lk_in
    db 0xF0, 0x07
.n169:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n170
    call lk_in
    db 0xF0, 0x50
.n170:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n171
    call lk_in
    db 0xF0, 0x58
.n171:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n172
    call lk_in
    db 0xF0, 0x9C
.n172:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n173
    call lk_in
    db 0xF0, 0x9D
.n173:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n174
    call lk_in
    db 0xF0, 0xC3
.n174:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n175
    call lk_in
    db 0xF0, 0xC8, 0x00, 0x00, 0x00
.n175:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n176
    call lk_in
    db 0xF0, 0xC9
.n176:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n177
    call lk_in
    db 0xF0, 0xD7
.n177:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n178
    call lk_in
    db 0xF0, 0x05, 0x01, 0x00, 0x00, 0x00
.n178:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n179
    call lk_in
    db 0xF0, 0xB0, 0x01
.n179:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n180
    call lk_in
    db 0xF0, 0xB8, 0x01, 0x00, 0x00, 0x00
.n180:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n181
    call lk_in
    db 0xF0, 0xD8, 0xC1
.n181:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n182
    call lk_in
    db 0xF0, 0xD9, 0xC9
.n182:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n183
    call lk_in
    db 0xF0, 0xDB, 0xE3
.n183:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n184
    call lk_in
    db 0xF0, 0xDF, 0xE0
.n184:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n185
    call lk_in
    db 0xF0, 0x0F, 0x20, 0xC1
.n185:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n186
    call lk_in
    db 0xF0, 0x0F, 0x0B
.n186:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n187
    call lk_in
    db 0xF0, 0xF4
.n187:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n188
    call lk_in
    db 0xF0, 0xFA
.n188:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n189
    call lk_in
    db 0xF0, 0xD1, 0xE1
.n189:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n190
    call lk_in
    db 0xF0, 0xC1, 0xE1, 0x03
.n190:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n191
    call lk_in
    db 0xF0, 0xD0, 0xE1
.n191:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n192
    call lk_in
    db 0xF0, 0x69, 0xD9, 0x01, 0x00, 0x00, 0x00
.n192:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n193
    call lk_in
    db 0xF0, 0xF7, 0xE1
.n193:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n194
    call lk_in
    db 0xF0, 0xF6, 0xF1
.n194:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n195
    call lk_in
    db 0xF0, 0x0F, 0xAF, 0xD9
.n195:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n196
    call lk_in
    db 0x66, 0xF0, 0x01, 0xD9
.n196:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n197
    call lk_in
    db 0xF0, 0x66, 0x01, 0xD9
.n197:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n198
    call lk_in
    db 0x26, 0xF0, 0x01, 0xD9
.n198:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n199
    call lk_in
    db 0xF0, 0x36, 0x01, 0xD9
.n199:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n200
    call lk_in
    db 0xF3, 0xF0, 0x01, 0xD9
.n200:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n201
    call lk_in
    db 0xF2, 0xF0, 0x01, 0xD9
.n201:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n202
    call lk_in
    db 0xF0, 0xF2, 0x01, 0xD9
.n202:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n203
    call lk_in
    db 0xF0, 0xF0, 0x01, 0xD9
.n203:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n204
    call lk_in
    db 0x66, 0x26, 0xF0, 0x01, 0xD9
.n204:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n205
    call lk_in
    db 0xF0, 0x26, 0x66, 0x01, 0xD9
.n205:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n206
    call lk_in
    db 0x66, 0xF0, 0x3E, 0x66, 0x01, 0xD9
.n206:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n207
    call lk_in
    db 0x36, 0x66, 0xF0, 0x26, 0x3E, 0x01, 0xD9
.n207:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n208
    call lk_in
    db 0xF0, 0x66, 0x66, 0x3E, 0x26, 0x36, 0xF0, 0x01, 0xD9
.n208:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n209
    call lk_in
    db 0x66, 0xF0, 0x01, 0x1E
.n209:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n210
    call lk_in
    db 0xF0, 0x66, 0x01, 0x1E
.n210:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n211
    call lk_in
    db 0x26, 0xF0, 0x01, 0x1E
.n211:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n212
    call lk_in
    db 0xF0, 0x36, 0x01, 0x1E
.n212:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n213
    call lk_in
    db 0xF3, 0xF0, 0x01, 0x1E
.n213:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n214
    call lk_in
    db 0xF2, 0xF0, 0x01, 0x1E
.n214:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n215
    call lk_in
    db 0xF0, 0xF2, 0x01, 0x1E
.n215:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n216
    call lk_in
    db 0xF0, 0xF0, 0x01, 0x1E
.n216:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n217
    call lk_in
    db 0x66, 0x26, 0xF0, 0x01, 0x1E
.n217:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n218
    call lk_in
    db 0xF0, 0x26, 0x66, 0x01, 0x1E
.n218:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n219
    call lk_in
    db 0x66, 0xF0, 0x3E, 0x66, 0x01, 0x1E
.n219:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n220
    call lk_in
    db 0x36, 0x66, 0xF0, 0x26, 0x3E, 0x01, 0x1E
.n220:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n221
    call lk_in
    db 0xF0, 0x66, 0x66, 0x3E, 0x26, 0x36, 0xF0, 0x01, 0x1E
.n221:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n222
    call lk_in
    db 0x66, 0xF0, 0x0F, 0xC1, 0xD9
.n222:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n223
    call lk_in
    db 0xF0, 0x66, 0x0F, 0xC1, 0xD9
.n223:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n224
    call lk_in
    db 0x26, 0xF0, 0x0F, 0xC1, 0xD9
.n224:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n225
    call lk_in
    db 0xF0, 0x36, 0x0F, 0xC1, 0xD9
.n225:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n226
    call lk_in
    db 0xF3, 0xF0, 0x0F, 0xC1, 0xD9
.n226:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n227
    call lk_in
    db 0xF2, 0xF0, 0x0F, 0xC1, 0xD9
.n227:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n228
    call lk_in
    db 0xF0, 0xF2, 0x0F, 0xC1, 0xD9
.n228:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n229
    call lk_in
    db 0xF0, 0xF0, 0x0F, 0xC1, 0xD9
.n229:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n230
    call lk_in
    db 0x66, 0x26, 0xF0, 0x0F, 0xC1, 0xD9
.n230:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n231
    call lk_in
    db 0xF0, 0x26, 0x66, 0x0F, 0xC1, 0xD9
.n231:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n232
    call lk_in
    db 0x66, 0xF0, 0x3E, 0x66, 0x0F, 0xC1, 0xD9
.n232:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n233
    call lk_in
    db 0x36, 0x66, 0xF0, 0x26, 0x3E, 0x0F, 0xC1, 0xD9
.n233:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n234
    call lk_in
    db 0xF0, 0x66, 0x66, 0x3E, 0x26, 0x36, 0xF0, 0x0F, 0xC1, 0xD9
.n234:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n235
    call lk_in
    db 0x66, 0xF0, 0x0F, 0xC1, 0x1E
.n235:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n236
    call lk_in
    db 0xF0, 0x66, 0x0F, 0xC1, 0x1E
.n236:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n237
    call lk_in
    db 0x26, 0xF0, 0x0F, 0xC1, 0x1E
.n237:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n238
    call lk_in
    db 0xF0, 0x36, 0x0F, 0xC1, 0x1E
.n238:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n239
    call lk_in
    db 0xF3, 0xF0, 0x0F, 0xC1, 0x1E
.n239:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n240
    call lk_in
    db 0xF2, 0xF0, 0x0F, 0xC1, 0x1E
.n240:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n241
    call lk_in
    db 0xF0, 0xF2, 0x0F, 0xC1, 0x1E
.n241:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n242
    call lk_in
    db 0xF0, 0xF0, 0x0F, 0xC1, 0x1E
.n242:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n243
    call lk_in
    db 0x66, 0x26, 0xF0, 0x0F, 0xC1, 0x1E
.n243:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n244
    call lk_in
    db 0xF0, 0x26, 0x66, 0x0F, 0xC1, 0x1E
.n244:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n245
    call lk_in
    db 0x66, 0xF0, 0x3E, 0x66, 0x0F, 0xC1, 0x1E
.n245:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n246
    call lk_in
    db 0x36, 0x66, 0xF0, 0x26, 0x3E, 0x0F, 0xC1, 0x1E
.n246:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n247
    call lk_in
    db 0xF0, 0x66, 0x66, 0x3E, 0x26, 0x36, 0xF0, 0x0F, 0xC1, 0x1E
.n247:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n248
    call lk_in
    db 0x66, 0xF0, 0x0F, 0xB1, 0x1E
.n248:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n249
    call lk_in
    db 0xF0, 0x66, 0x0F, 0xB1, 0x1E
.n249:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n250
    call lk_in
    db 0x26, 0xF0, 0x0F, 0xB1, 0x1E
.n250:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n251
    call lk_in
    db 0xF0, 0x36, 0x0F, 0xB1, 0x1E
.n251:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n252
    call lk_in
    db 0xF3, 0xF0, 0x0F, 0xB1, 0x1E
.n252:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n253
    call lk_in
    db 0xF2, 0xF0, 0x0F, 0xB1, 0x1E
.n253:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n254
    call lk_in
    db 0xF0, 0xF2, 0x0F, 0xB1, 0x1E
.n254:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n255
    call lk_in
    db 0xF0, 0xF0, 0x0F, 0xB1, 0x1E
.n255:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n256
    call lk_in
    db 0x66, 0x26, 0xF0, 0x0F, 0xB1, 0x1E
.n256:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n257
    call lk_in
    db 0xF0, 0x26, 0x66, 0x0F, 0xB1, 0x1E
.n257:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n258
    call lk_in
    db 0x66, 0xF0, 0x3E, 0x66, 0x0F, 0xB1, 0x1E
.n258:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n259
    call lk_in
    db 0x36, 0x66, 0xF0, 0x26, 0x3E, 0x0F, 0xB1, 0x1E
.n259:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n260
    call lk_in
    db 0xF0, 0x66, 0x66, 0x3E, 0x26, 0x36, 0xF0, 0x0F, 0xB1, 0x1E
.n260:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n261
    call lk_in
    db 0x66, 0xF0, 0x83, 0x2E, 0x11
.n261:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n262
    call lk_in
    db 0xF0, 0x66, 0x83, 0x2E, 0x11
.n262:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n263
    call lk_in
    db 0x26, 0xF0, 0x83, 0x2E, 0x11
.n263:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n264
    call lk_in
    db 0xF0, 0x36, 0x83, 0x2E, 0x11
.n264:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n265
    call lk_in
    db 0xF3, 0xF0, 0x83, 0x2E, 0x11
.n265:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n266
    call lk_in
    db 0xF2, 0xF0, 0x83, 0x2E, 0x11
.n266:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n267
    call lk_in
    db 0xF0, 0xF2, 0x83, 0x2E, 0x11
.n267:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n268
    call lk_in
    db 0xF0, 0xF0, 0x83, 0x2E, 0x11
.n268:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n269
    call lk_in
    db 0x66, 0x26, 0xF0, 0x83, 0x2E, 0x11
.n269:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n270
    call lk_in
    db 0xF0, 0x26, 0x66, 0x83, 0x2E, 0x11
.n270:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n271
    call lk_in
    db 0x66, 0xF0, 0x3E, 0x66, 0x83, 0x2E, 0x11
.n271:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n272
    call lk_in
    db 0x36, 0x66, 0xF0, 0x26, 0x3E, 0x83, 0x2E, 0x11
.n272:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n273
    call lk_in
    db 0xF0, 0x66, 0x66, 0x3E, 0x26, 0x36, 0xF0, 0x83, 0x2E, 0x11
.n273:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n274
    call lk_in
    db 0x65, 0x67, 0xF0, 0x01, 0x1C
.n274:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n275
    call lk_in
    db 0x65, 0x67, 0xF0, 0x01, 0xD9
.n275:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n276
    call lk_in
    db 0x65, 0x67, 0xF0, 0x0F, 0xC1, 0x1C
.n276:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n277
    call lk_in
    db 0xF0, 0x67, 0x65, 0x01, 0x1C
.n277:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n278
    call lk_in
    db 0xF0, 0x67, 0x65, 0x01, 0xD9
.n278:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n279
    call lk_in
    db 0xF0, 0x67, 0x65, 0x0F, 0xC1, 0x1C
.n279:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n280
    call lk_in
    db 0x67, 0xF0, 0x65, 0x66, 0x01, 0x1C
.n280:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n281
    call lk_in
    db 0x67, 0xF0, 0x65, 0x66, 0x01, 0xD9
.n281:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n282
    call lk_in
    db 0x67, 0xF0, 0x65, 0x66, 0x0F, 0xC1, 0x1C
.n282:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n283
    call lk_in
    db 0x67, 0x67, 0x65, 0xF0, 0x67, 0x01, 0x1C
.n283:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n284
    call lk_in
    db 0x67, 0x67, 0x65, 0xF0, 0x67, 0x01, 0xD9
.n284:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n285
    call lk_in
    db 0x67, 0x67, 0x65, 0xF0, 0x67, 0x0F, 0xC1, 0x1C
.n285:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n286
    call lk_in
    db 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0x01, 0x1E
.n286:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n287
    call lk_in
    db 0x3E, 0xF0, 0x26, 0x66, 0x3E, 0xF0, 0x26, 0x66, 0x3E, 0xF0, 0x26, 0x01, 0x1E
.n287:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n288
    call lk_in
    db 0x3E, 0x26, 0x66, 0x3E, 0x26, 0x66, 0x3E, 0x26, 0x66, 0x3E, 0x26, 0x01, 0x1E
.n288:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n289
    call lk_in
    db 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0x01, 0xD9
.n289:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n290
    call lk_in
    db 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0x01, 0x1E
.n290:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n291
    call lk_in
    db 0x3E, 0xF0, 0x26, 0x66, 0x3E, 0xF0, 0x26, 0x66, 0x3E, 0xF0, 0x26, 0x66, 0x01, 0x1E
.n291:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n292
    call lk_in
    db 0x3E, 0x26, 0x66, 0x3E, 0x26, 0x66, 0x3E, 0x26, 0x66, 0x3E, 0x26, 0x66, 0x01, 0x1E
.n292:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n293
    call lk_in
    db 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0x01, 0xD9
.n293:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n294
    call lk_in
    db 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0x01, 0x1E
.n294:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n295
    call lk_in
    db 0x3E, 0xF0, 0x26, 0x66, 0x3E, 0xF0, 0x26, 0x66, 0x3E, 0xF0, 0x26, 0x66, 0x3E, 0x01, 0x1E
.n295:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n296
    call lk_in
    db 0x3E, 0x26, 0x66, 0x3E, 0x26, 0x66, 0x3E, 0x26, 0x66, 0x3E, 0x26, 0x66, 0x3E, 0x01, 0x1E
.n296:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n297
    call lk_in
    db 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0x01, 0xD9
.n297:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n298
    call lk_in
    db 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0x01, 0x1E
.n298:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n299
    call lk_in
    db 0x3E, 0xF0, 0x26, 0x66, 0x3E, 0xF0, 0x26, 0x66, 0x3E, 0xF0, 0x26, 0x66, 0x3E, 0xF0, 0x01, 0x1E
.n299:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n300
    call lk_in
    db 0x3E, 0x26, 0x66, 0x3E, 0x26, 0x66, 0x3E, 0x26, 0x66, 0x3E, 0x26, 0x66, 0x3E, 0x26, 0x01, 0x1E
.n300:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n301
    call lk_in
    db 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0xF0, 0x01, 0xD9
.n301:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n302
    call lk_in
    db 0x66, 0x26, 0xF0, 0x66, 0x26, 0xF0, 0x66, 0x26, 0xF0, 0x66, 0x0F, 0xC1, 0x1E
.n302:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n303
    call lk_in
    db 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x0F, 0xC1, 0x1E
.n303:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n304
    call lk_in
    db 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x0F, 0xC1, 0xD9
.n304:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n305
    call lk_in
    db 0x66, 0x26, 0xF0, 0x66, 0x26, 0xF0, 0x66, 0x26, 0xF0, 0x66, 0x26, 0x0F, 0xC1, 0x1E
.n305:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n306
    call lk_in
    db 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x26, 0x0F, 0xC1, 0x1E
.n306:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n307
    call lk_in
    db 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x26, 0x0F, 0xC1, 0xD9
.n307:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n308
    call lk_in
    db 0x66, 0x26, 0xF0, 0x66, 0x26, 0xF0, 0x66, 0x26, 0xF0, 0x66, 0x26, 0xF0, 0x0F, 0xC1, 0x1E
.n308:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n309
    call lk_in
    db 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x0F, 0xC1, 0x1E
.n309:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n310
    call lk_in
    db 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x0F, 0xC1, 0xD9
.n310:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n311
    call lk_in
    db 0x66, 0x26, 0xF0, 0x66, 0x26, 0xF0, 0x66, 0x26, 0xF0, 0x66, 0x26, 0xF0, 0x66, 0x0F, 0xC1, 0x1E
.n311:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n312
    call lk_in
    db 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x0F, 0xC1, 0x1E
.n312:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n313
    call lk_in
    db 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x0F, 0xC1, 0xD9
.n313:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n314
    call lk_in
    db 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x81, 0x06, 0x05, 0x01, 0x00, 0x00
.n314:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n315
    call lk_in
    db 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x81, 0x06, 0x05, 0x01, 0x00, 0x00
.n315:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5
    BEGIN
    mov dword [ss:RESUME], .n316
    call lk_in
    db 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x26, 0x3E, 0x66, 0x26, 0x81, 0x06, 0x05, 0x01, 0x00, 0x00
.n316:
    mov esp, 0x38000
    call lk_out
    LKF 0x8D5

    mov al, 1
    out STATUS_PORT, al
    hlt
