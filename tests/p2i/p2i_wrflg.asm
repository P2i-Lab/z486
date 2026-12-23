; p2i_wrflg: ADD ... XOR and the others with an operand in a page that refuses the write: the flags in the frame are those from before, and the
; instruction starts again with them (wrflg). The words demanded are a real Intel processor's (i5, /dev/kvm).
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
%define PTE 0x1088
    jmp near body
pf3:                            ; error code, EIP, CS, EFLAGS: show, repair the page, go on
    push eax
    mov eax, [ss:esp + 16]
    and eax, 0xCD5
    out DATA_PORT, eax
    mov eax, [ss:esp + 8]
    sub eax, [ss:RESUME + 4]
    out DATA_PORT, eax
    or dword [ss:PTE], 2
    invlpg [ss:0x22000]
    pop eax
    add esp, 4
    iretd

%macro CQ 4+                    ; address in the page, the instruction in front, the one behind, the instruction
    BEGIN
    mov dword [0x22000 + %1], 0xFFFFFF7F
    mov dword [RESUME + 4], %%i
    mov edx, 0x12345678
    mov ecx, 3
    mov ebx, 5
    mov esi, 0x20020
    mov edi, 0x20020
    and dword [PTE], ~2
    invlpg [0x22000]
    mov ah, 0xD5
    %2
%%i: %4
    %3
%%n: pushfd
    pop eax
    cld
    and eax, MSK
    out DATA_PORT, eax
    mov eax, [0x22000 + %1]
    out DATA_PORT, eax
    OUTR edx
    OUTR ebx
    or dword [PTE], 2
    invlpg [0x22000]
%endmacro
body:
    mov eax, CODE_BASE + idt + 0x70
    mov dword [eax], 0x00080000 | (pf3 - $$)
    mov dword [eax + 4], 0x00008E00
    mov eax, cr0
    or eax, 0x10000
    mov cr0, eax
    mov dword [0x20000], 0xFFFFFFFE
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, add byte [0x22000], 0x7F
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, add word [0x22000], 0x1234
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, add dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, add dword [0x22000], 0x81234567
%define MSK 0xCD5
    CQ 2, {cmp ecx, 7}, {nop}, add dword [0x22002], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, add [0x22000], edx
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, add [0x22000], dx
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, add [0x22000], dl
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, or byte [0x22000], 0x7F
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, or word [0x22000], 0x1234
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, or dword [0x22000], byte 1
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, or dword [0x22000], 0x81234567
%define MSK 0xCC5
    CQ 2, {cmp ecx, 7}, {nop}, or dword [0x22002], byte 1
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, or [0x22000], edx
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, or [0x22000], dx
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, or [0x22000], dl
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, adc byte [0x22000], 0x7F
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, adc word [0x22000], 0x1234
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, adc dword [0x22000], 0x81234567
%define MSK 0xCD5
    CQ 2, {cmp ecx, 7}, {nop}, adc dword [0x22002], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, adc [0x22000], edx
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, adc [0x22000], dx
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, adc [0x22000], dl
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, sbb byte [0x22000], 0x7F
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, sbb word [0x22000], 0x1234
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, sbb dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, sbb dword [0x22000], 0x81234567
%define MSK 0xCD5
    CQ 2, {cmp ecx, 7}, {nop}, sbb dword [0x22002], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, sbb [0x22000], edx
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, sbb [0x22000], dx
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, sbb [0x22000], dl
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, and byte [0x22000], 0x7F
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, and word [0x22000], 0x1234
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, and dword [0x22000], byte 1
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, and dword [0x22000], 0x81234567
%define MSK 0xCC5
    CQ 2, {cmp ecx, 7}, {nop}, and dword [0x22002], byte 1
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, and [0x22000], edx
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, and [0x22000], dx
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, and [0x22000], dl
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, sub byte [0x22000], 0x7F
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, sub word [0x22000], 0x1234
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, sub dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, sub dword [0x22000], 0x81234567
%define MSK 0xCD5
    CQ 2, {cmp ecx, 7}, {nop}, sub dword [0x22002], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, sub [0x22000], edx
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, sub [0x22000], dx
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, sub [0x22000], dl
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, xor byte [0x22000], 0x7F
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, xor word [0x22000], 0x1234
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, xor dword [0x22000], byte 1
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, xor dword [0x22000], 0x81234567
%define MSK 0xCC5
    CQ 2, {cmp ecx, 7}, {nop}, xor dword [0x22002], byte 1
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, xor [0x22000], edx
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, xor [0x22000], dx
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, xor [0x22000], dl
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, inc dword [0x22000]
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, dec word [0x22000]
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, neg byte [0x22000]
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, not dword [0x22000]
%define MSK 0xCC5
    CQ 0, {cmp ecx, 7}, {nop}, shl dword [0x22000], 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, rcl dword [0x22000], 1
%define MSK 0x4D5
    CQ 0, {cmp ecx, 7}, {nop}, rcr word [0x22000], cl
%define MSK 0x4C5
    CQ 0, {cmp ecx, 7}, {nop}, sar byte [0x22000], 2
%define MSK 0x4C5
    CQ 0, {cmp ecx, 7}, {nop}, shld [0x22000], edx, 3
%define MSK 0x441
    CQ 0, {cmp ecx, 7}, {nop}, bts dword [0x22000], 7
%define MSK 0x441
    CQ 0, {cmp ecx, 7}, {nop}, btc [0x22000], ecx
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, xadd [0x22000], edx
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, cmpxchg [0x22000], edx
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, xchg [0x22000], edx
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, setc byte [0x22000]
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, mov [0x22000], edx
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {nop}, lock adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {push edx}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {cmp edx, edx}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {stc}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {cmc}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {std}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {repe cmpsb}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {mov [0x20010], edx}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {add edx, [0x20000]}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {sahf}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {jc short $+2}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {jnc short $+2}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {inc ebx}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {adc ebx, 0}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {adc ebx, [0x20000]}, adc dword [0x22000], byte 1
%define MSK 0x4C1
    CQ 0, {cmp ecx, 7}, {shl ebx, 3}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp ecx, 7}, {mov ebx, [0x20000]}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {add ebx, [0x20000]}, {cmp edx, edx}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {add ebx, [0x20000]}, {cmp edx, edx}, mov [0x22000], edx
%define MSK 0xCD5
    CQ 0, {sub ebx, [0x20000]}, {cmp edx, edx}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {sub ebx, [0x20000]}, {cmp edx, edx}, mov [0x22000], edx
%define MSK 0xCD5
    CQ 0, {stc}, {cmp edx, edx}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {stc}, {cmp edx, edx}, mov [0x22000], edx
%define MSK 0xCD5
    CQ 0, {sahf}, {cmp edx, edx}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {sahf}, {cmp edx, edx}, mov [0x22000], edx
%define MSK 0xCD5
    CQ 0, {cmp dword [0x20000], byte -1}, {cmp edx, edx}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {cmp dword [0x20000], byte -1}, {cmp edx, edx}, mov [0x22000], edx
%define MSK 0xCD5
    CQ 0, {add dword [0x20004], byte 1}, {cmp edx, edx}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {add dword [0x20004], byte 1}, {cmp edx, edx}, mov [0x22000], edx
%define MSK 0xCD5
    CQ 0, {shr ecx, 1}, {cmp edx, edx}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {shr ecx, 1}, {cmp edx, edx}, mov [0x22000], edx
%define MSK 0xCD5
    CQ 0, {neg ebx}, {cmp edx, edx}, adc dword [0x22000], byte 1
%define MSK 0xCD5
    CQ 0, {neg ebx}, {cmp edx, edx}, mov [0x22000], edx

    mov al, 1
    out STATUS_PORT, al
    hlt
