; p2i_evtf1: the single-step trap behind each kind of instruction: EIP, EFLAGS, ESP, DR6 (repstep, sshold). The words demanded are ours; those of a
; real Intel processor (i5, /dev/kvm) differ in cases 2a 2b 2c 2f 30 34 (hexadecimal): INT n behind MOV SS, OUTS (KVM runs it in software) and the T
; bit of a task.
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
; the single-step trap behind each kind of instruction: EIP, EFLAGS image, ESP, DR6 of each trap, until EIP reaches the end label
SA_END equ 0x20410
    jmp st_go
st_db:
    push eax
    mov eax, [esp + 4]
    out DATA_PORT, eax
    mov eax, [esp + 12]
    out DATA_PORT, eax
    lea eax, [esp + 4]
    out DATA_PORT, eax
    mov eax, dr6
    and eax, 0xE00F
    out DATA_PORT, eax
    xor eax, eax
    mov dr6, eax
    mov eax, [esp + 4]
    cmp eax, [ss:SA_END]
    jb .k
    and dword [esp + 12], 0xFFFFFEFF
.k: pop eax
    iretd
st_soft:
    nop
    iretd
st_near:
    ret
st_far:
    retf
st_farw:
    o16 retf
st_gate:
    retf
%macro SGATE 3
    mov word [CODE_BASE + idt + 8 * %1], %2
    mov word [CODE_BASE + idt + 8 * %1 + 2], 0x08
    mov word [CODE_BASE + idt + 8 * %1 + 4], %3
    mov word [CODE_BASE + idt + 8 * %1 + 6], 0
%endmacro
st_go:
    SGATE 1, st_db, 0x8E00
    SGATE 3, st_soft, 0x8E00
    SGATE 4, st_soft, 0x8E00
    SGATE 0x20, st_soft, 0x8E00
    SGATE 0x30, st_soft, 0x8F00         ; a trap gate
    mov word [CODE_BASE + gdt + 0x30], st_gate
    mov edi, 0x21000
    mov ecx, 0x800
    xor eax, eax
    rep stosd
    xor eax, eax
    mov dr6, eax
    fninit
%macro TFS 1-*
    BEGIN
    mov dword [ss:SA_END], %%end
    mov dword [ss:0x20420], 0x37000
    mov word [ss:0x20424], 0x10
    mov dword [ss:0x20428], st_far
    mov word [ss:0x2042C], 0x08
    mov dword [ss:0x20430], %%after
    mov word [ss:0x20434], 0x08
    mov esi, 0x21000
    mov edi, 0x22000
    mov ecx, 3
    mov edx, 0x80
    mov ebx, 0x10
    mov eax, 0x10
    push dword 0x2                      ; for a POPFD that clears TF
    push dword 0x102
    popfd
 %rep %0
    %1
  %rotate 1
 %endrep
%%after:
    nop
%%end:
    nop
    nop
    mov esp, 0x38000
%endmacro
    TFS {nop}
    TFS {pushfd}
    TFS {pushf}
    TFS {popfd}, {nop}
    TFS {o16 popf}, {nop}
    TFS {push dword 0x102}, {popfd}, {nop}
    TFS {push dword 0x302}, {popfd}, {cli}
    TFS {int 0x20}
    TFS {int 0x30}
    TFS {int3}
    TFS {into}
    TFS {mov ss, bx}
    TFS {mov ss, bx}, {nop}
    TFS {mov ss, bx}, {mov ss, bx}, {nop}
    TFS {push ss}, {pop ss}, {nop}
    TFS {lss esp, [ss:0x20420]}
    TFS {mov ss, bx}, {int 0x20}
    TFS {mov ss, bx}, {pushfd}
    TFS {mov ss, bx}, {rep movsb}
    TFS {call dword st_near}
    TFS {call far [ss:0x20428]}
    TFS {call dword 0x30:0}
    TFS {jmp far [ss:0x20430]}
    TFS {sti}, {cli}
    TFS {jmp short $ + 2}
    TFS {jz short $ + 2}
    TFS {jnz short $ + 2}
    TFS {loop $ + 2}
    TFS {lock add dword [0x21000], 1}
    TFS {xchg [0x21000], eax}
    TFS {mov eax, cr0}, {mov cr0, eax}
    TFS {mov eax, cr3}, {mov cr3, eax}
    TFS {lgdt [cs:gdt_desc]}
    TFS {mov ds, bx}
    TFS {les eax, [ss:0x20420]}
    TFS {fldpi}, {fstp st0}
    TFS {fild dword [0x21000]}, {fistp dword [0x21004]}
    TFS {fwait}
    TFS {in al, dx}
    TFS {out dx, al}
    TFS {insb}
    TFS {outsb}
    TFS {rep outsb}
    TFS {rep insb}
    TFS {enter 0, 0}
    TFS {leave}
    TFS {xor edx, edx}, {div ebx}
    TFS {mul ebx}
    TFS {bswap eax}
    TFS {cmpxchg [0x21000], ebx}
    TFS {invlpg [0x21000]}
    TFS {wbinvd}
    TFS {xor eax, eax}, {mov dr7, eax}
    TFS {mov eax, dr6}
    TFS {pushad}, {popad}
    TFS {mov eax, [0x21000]}, {add eax, [0x21004]}
    TFS {push eax}, {pop eax}

    mov al, 1
    out STATUS_PORT, al
    hlt
