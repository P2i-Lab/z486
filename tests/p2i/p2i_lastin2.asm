; p2i_lastin2: as p2i_lastin with other instructions: prefixes, segment registers, flags, x87, ports, system instructions (repflt, dpfirst). The words
; demanded are ours; those of a real Intel processor (i5, /dev/kvm) differ in cases 12 1c 29 2c 37 5b 65 6f 7c 7f 8a 8c (hexadecimal): flags and
; results that Intel leaves undefined, the upper half of SMSW r32, POPF with NT, bit 10 of DR7.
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
; h_lastin2: with other instructions (prefixes, segment registers, flags, x87, ports, system instructions): an instruction is the last one of its page and the next page is absent: the page fault of the fetch behind it must find nothing left over of it.
; Then the same instructions under TF with the gate of #DB not present: the #NP comes from the delivery behind the instruction.
; Each event: the vector and the error code, EIP, ECX, ESI, EDI, EAX, EBX, ESP, EFLAGS (and CR2 for the page fault); behind it the same registers again.
FEND  equ 0x41000                    ; the fragment ends here
OEND  equ 0x31000                    ; the same place as an offset in CS
VBACK equ 0x23000
VTF   equ 0x23004                    ; 1: the second kind
VCNT  equ 0x23008
NIDT  equ 0x26000
    jmp strict near li_go
lh_pf:
    push dword 0x0E
    jmp strict near lh_ev
lh_np:
    push dword 0x0B
    jmp strict near lh_ev
lh_gp:
    push dword 0x0D
    jmp strict near lh_ev
lh_ts:
    push dword 0x0A
    jmp strict near lh_ev
lh_ss:
    push dword 0x0C
    jmp strict near lh_ev
lh_df:
    push dword 0x08
    jmp strict near lh_ev
lh_db:
    push dword 0
    push dword 1
    jmp strict near lh_ev
lh_de:
    push dword 0
    push dword 0
    jmp strict near lh_ev
lh_ud:
    push dword 0
    push dword 6
    jmp strict near lh_ev
lh_ev:                               ; vector, error code, EIP, CS, EFLAGS
    pushad
    mov ebp, esp
    mov eax, [ebp + 32]
    shl eax, 16
    mov ax, [ebp + 36]
    or eax, 0xE0000000
    out DATA_PORT, eax
    mov eax, [ebp + 40]
    out DATA_PORT, eax
    mov eax, [ebp + 24]              ; ECX
    out DATA_PORT, eax
    mov eax, [ebp + 4]               ; ESI
    out DATA_PORT, eax
    mov eax, [ebp]                   ; EDI
    out DATA_PORT, eax
    mov eax, [ebp + 28]              ; EAX
    out DATA_PORT, eax
    mov eax, [ebp + 16]              ; EBX
    out DATA_PORT, eax
    lea eax, [ebp + 52]              ; ESP in front of the event
    out DATA_PORT, eax
    mov eax, [ebp + 48]
    and eax, 0x00FD7FD5
    out DATA_PORT, eax
    cmp dword [ebp + 32], 0x0E
    jne .nocr
    mov eax, cr2
    and eax, ~7
    out DATA_PORT, eax
.nocr:
    or dword [PTAB + 0x41 * 4], 1
    invlpg [FEND]
    and dword [ebp + 48], ~0x100     ; no more steps
    dec dword [VCNT]
    js .stop
    popad
    add esp, 8
    iretd
.stop:                               ; it never ends: give up this case
    popad
    mov esp, 0x38000
    jmp dword [VBACK]
%macro FR 1+                         ; the instruction
    BEGIN
    mov esp, 0x38000
    mov dword [VBACK], %%n
    mov esi, CODE_BASE + %%s
    mov edi, FEND - (%%e - %%s)
    mov ecx, %%e - %%s
    cld
    rep movsb
    mov dword [VCNT], 3
    mov eax, [VTF]
    test eax, eax
    jnz %%t
    and dword [PTAB + 0x41 * 4], ~1
    invlpg [FEND]
%%t:
    shl eax, 8
    or eax, 2
    mov [0x23010], eax
    mov dword [0x23014], 8
    mov dword [0x23018], OEND - (%%e - %%s)
    call setreg
    mov esp, 0x37F00
    push dword [0x23010]
    push dword [0x23014]
    push dword [0x23018]
    iretd
%%s: %1
%%e:
%%n: call after
%endmacro
setreg:
    mov edi, 0x37E00                 ; stack (its last 64 bytes hold the return address), source and destination
    mov ecx, 0x70
    mov eax, 0x00037F40
    cld
    rep stosd
    mov edi, 0x24000
    mov ecx, 0x40
    mov eax, 0x00000010
.a: mov [edi], eax
    add eax, 0x00000004
    add edi, 4
    dec ecx
    jnz .a
    mov eax, 0x00000010
    mov ebx, 0x00024010
    mov ecx, 5
    mov edx, 0
    mov esi, 0x24000
    mov edi, 0x25000
    mov ebp, 0x37F20
    ret
after:                               ; the registers behind the event
    pushfd
    push eax
    out DATA_PORT, eax
    mov eax, ecx
    out DATA_PORT, eax
    mov eax, esi
    out DATA_PORT, eax
    mov eax, edi
    out DATA_PORT, eax
    mov eax, ebx
    out DATA_PORT, eax
    mov eax, edx
    out DATA_PORT, eax
    mov eax, ebp
    out DATA_PORT, eax
    lea eax, [esp + 8]
    out DATA_PORT, eax
    mov eax, [esp + 4]
    and eax, 0x00FD7FD5
    out DATA_PORT, eax
    pop eax
    popfd
    mov eax, 0x10
    mov ds, ax
    mov es, ax
    cld
    ret 0
li_go:
    mov dword [ss:RESUME], li_end
    mov esi, CODE_BASE + idt
    mov edi, NIDT
    mov ecx, 0x31 * 2
    cld
    rep movsd
%macro G 2
    mov dword [NIDT + %1 * 8], 0x00080000 + %2
    mov dword [NIDT + %1 * 8 + 4], 0x00008E00
%endmacro
    G 0, lh_de
    G 1, lh_db
    G 6, lh_ud
    G 8, lh_df
    G 10, lh_ts
    G 11, lh_np
    G 12, lh_ss
    G 13, lh_gp
    G 14, lh_pf
    mov word [0x23100], 0x31 * 8 - 1
    mov dword [0x23102], NIDT
    lidt [0x23100]
    mov edi, FEND                    ; behind the fragment: JMP [VBACK]
    mov dword [edi], 0x0025FF36
    mov dword [edi + 4], 0x00000230
    mov byte [edi], 0x36
    mov byte [edi + 1], 0xFF
    mov byte [edi + 2], 0x25
    mov dword [edi + 3], VBACK
    mov dword [0x24100], 0x1000
    mov dword [0x24104], 0x10
    mov dword [0x23300], 0x24000
    mov dword [0x23304], 0x10
    mov dword [0x23308], 0x37F00
    mov dword [0x2330C], 0x10
    mov dword [0x23310], 0x037F
    fninit
    fld1
    fld1
%assign TFK 0
%rep 2
    mov dword [VTF], TFK
%if TFK
    mov byte [NIDT + 1 * 8 + 5], 0x0E ; #DB's gate is not present
%endif
    FR db 0x67, 0xF3, 0xA4           ; REP MOVSB with a 16-bit address (count 0 in CX: no)
    FR db 0x66, 0xF3, 0xA5
    FR db 0xF3, 0x66, 0xA5
    FR db 0x67, 0xA5
    FR db 0xF3, 0x26, 0xA5
    FR db 0xF2, 0xA5                 ; REPNE MOVSD
    FR db 0xF2, 0xA4
    FR db 0xF3, 0x6C                 ; REP INSB from port 5
    FR mov ds, ax
    FR mov fs, ax
    FR mov ss, ax
    FR push es
    FR pop es
    FR les edi, [0x23300]
    FR lds esi, [0x23300]
    FR lss esp, [0x23308]
    FR popfd
    FR popf
    FR sahf
    FR lahf
    FR cli
    FR sti
    FR cmc
    FR cld
    FR aam
    FR aad
    FR daa
    FR aaa
    FR cdq
    FR cwde
    FR push dword [esi]
    FR pop dword [esi]
    FR add esp, 4
    FR inc esp
    FR xchg esp, ebp
    FR not dword [esi]
    FR neg ecx
    FR shl dword [esi], 3
    FR rcr dword [esi], 4
    FR shrd [esi], ebx, 7
    FR bsr ecx, eax
    FR bsf ecx, edx
    FR idiv ebx
    FR imul ecx, ebx, 9
    FR movsx ecx, byte [esi]
    FR movzx ecx, word [esi]
    FR sete cl
    FR sete byte [esi]
    FR test ecx, 5
    FR cmp ecx, 5
    FR mov ecx, cr0
    FR mov ecx, cr3
    FR mov cr3, edx
    FR clts
    FR mov ecx, dr7
    FR invlpg [0x24000]
    FR wbinvd
    FR lock inc dword [esi]
    FR lock add [esi], ecx
    FR lidt [0x23100]
    FR lmsw dx
    FR fninit
    FR fld1
    FR fild dword [esi]
    FR fld qword [esi]
    FR fstp dword [esi]
    FR fnstsw ax
    FR fnstcw [esi]
    FR fldcw [0x23310]
    FR fnclex
    FR wait
    FR fadd dword [esi]
    FR in al, 5
    FR out 5, al
    FR mov [0x24020], eax
    FR mov eax, [0x24020]
    FR cmpsb
    FR scasb
    FR stosw
    FR lodsw
    FR loopne $ + 2
    FR jmp short $ + 2
    FR jz near $ + 6
%assign TFK TFK + 1
%endrep
li_end:

    mov al, 1
    out STATUS_PORT, al
    hlt
