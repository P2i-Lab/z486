; p2i_lim64k.asm (P2i Lab): data accesses at the edge of a segment, with 16-bit and 32-bit addresses.
;
; Twenty descriptors (expand-up with the limits 0, 1, 3, 7FFFh, FFFDh to 10003h and 1FFFFh; expand-down with and without the B bit),
; for each the offsets from the limit - 4 to the limit + 3, FFFCh to FFFFh and 0, and for each of these 42 instructions: loads, stores,
; operations in memory, PUSH, MOVZX, CMP with an immediate, x87 loads and stores, of 1, 2, 4 and 8 bytes, with a 16-bit address (the upper half of
; the register is not zero) and a 32-bit one. An access faults (#GP(0)) exactly when one of its bytes is outside the segment: its
; first or its last byte beyond the limit or beyond 4 GB (expand-up), at or below the limit or beyond FFFFh or 4 GB (expand-down). The
; offset of a 16-bit address plus the size does not wrap at 64 KB: a dword at FFFFh reaches 10002h. Only the second half of a
; quadword has an address of its own, which wraps (as the selector of a far pointer does on a real 386EX; for the x87's operands
; no measurement is known): a quadword at FFFCh takes its second half at 0. The program works out what is expected with the
; arithmetic instructions, and checks the fault, the register loaded and the memory written.
; Port E4: a checksum of the faults and the number of accesses; or the limit, the kind of descriptor (0 up, 1 down, 2 down with B),
; the offset, the instruction's number, fault taken (1) or not, EAX, the two dwords in memory. Status port E0: 01, or F1 at the first
; difference.
BITS 16
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODEB       equ 0x00010000              ; this image
BASE        equ 0x00050000              ; the segment's base
VAR         equ 0x00009000
LIM         equ VAR
TYP         equ VAR + 4
OFFS        equ VAR + 8
GOT         equ VAR + 12
RESUME      equ VAR + 16
SUM         equ VAR + 20
CNT         equ VAR + 24
REAX        equ VAR + 28
EXPF        equ VAR + 32
DIX         equ VAR + 36
OIX         equ VAR + 40
SIX         equ VAR + 44
ERRC        equ VAR + 48
OFF2        equ VAR + 52                ; the second dword's offset
PAT         equ 0x5A5A5A5A

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    lgdt [gdtr]
    lidt [idtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:pm
BITS 32
pm: mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov ss, ax
    mov esp, 0x8000
    fninit
    fld1
    mov edi, BASE - 64                      ; the segment's bytes
    mov ecx, (0x20000 + 128) / 4
    mov eax, PAT
    rep stosd
    xor eax, eax
    mov [SUM], eax
    mov [CNT], eax
    mov [ERRC], eax
    mov [DIX], eax
next_desc:
    mov ebx, [DIX]
    mov eax, [CODEB + desctab + ebx*8]      ; the limit
    mov edx, [CODEB + desctab + ebx*8 + 4]  ; the kind
    mov [LIM], eax
    mov [TYP], edx
    mov [CODEB + gdt + 0x18], ax
    shr eax, 16
    mov ah, 0x93
    test edx, edx
    jz .up
    mov ah, 0x97
    cmp edx, 2
    jne .up
    or al, 0x40
.up:
    mov [CODEB + gdt + 0x18 + 5], ah
    mov [CODEB + gdt + 0x18 + 6], al
    mov ax, 0x18
    mov gs, ax
    mov dword [OIX], 0
next_off:
    mov ebx, [OIX]
    mov eax, [CODEB + offtab + ebx*4]
    cmp ebx, 8
    jae .abs
    add eax, [LIM]
.abs:
    mov [OFFS], eax
    mov dword [SIX], 0
next_stub:
    mov esi, [SIX]
    shl esi, 5
    add esi, CODEB + stubs                  ; entry, resume, size, EAX, the memory's two dwords, 16-bit address, -
    mov eax, [OFFS]
    cmp dword [esi + 24], 0
    je .a32
    cmp eax, 0xFFFF
    ja skip
.a32:
    lea edx, [eax + 4]
    mov [OFF2], edx
    mov edx, [esi + 8]                      ; expected: does it fault ?
    mov dword [EXPF], 1
    cmp edx, 8
    jne .one
    cmp dword [esi + 24], 0
    je .one
    and dword [OFF2], 0xFFFF
    mov edx, 4                              ; a quadword with a 16-bit address: its two halves
    call outside
    jc .known
    push eax
    mov eax, [OFF2]
    mov edx, 4
    call outside
    pop eax
    jc .known
    jmp .fits
.one:
    call outside
    jc .known
.fits:
    mov dword [EXPF], 0
.known:
    mov edi, eax
    cmp dword [esi + 24], 0
    je .full
    or edi, 0xBEEF0000
.full:
    mov eax, [esi + 4]
    mov [RESUME], eax
    mov dword [GOT], 0
    mov ebx, [esi]
    mov eax, 0x77777777
    mov ecx, 0xA5A5A5A5
    call ebx
    mov [REAX], eax
    mov eax, [GOT]
    cmp eax, [EXPF]
    jne bad
    mov edx, [SUM]
    rol edx, 1
    add edx, eax
    mov [SUM], edx
    inc dword [CNT]
    mov edi, [OFFS]
    test eax, eax
    jnz .faulted
    mov eax, [REAX]                         ; no fault: the register and the memory that the instruction leaves
    cmp eax, [esi + 12]
    jne bad
    mov eax, [BASE + edi]
    cmp eax, [esi + 16]
    jne bad
    mov edx, [OFF2]
    mov eax, [BASE + edx]
    cmp eax, [esi + 20]
    jne bad
    mov dword [BASE + edi], PAT
    mov dword [BASE + edx], PAT
    jmp .mem
.faulted:
    cmp dword [REAX], 0x77777777            ; a fault: nothing is changed
    jne bad
    cmp dword [BASE + edi], PAT
    jne bad
    mov edx, [OFF2]
    cmp dword [BASE + edx], PAT
    jne bad
.mem:
    cmp dword [BASE + edi - 4], PAT
    jne bad
skip:
    inc dword [SIX]
    cmp dword [SIX], strict dword NSTUB
    jb next_stub
    inc dword [OIX]
    cmp dword [OIX], NOFF
    jb next_off
    inc dword [DIX]
    cmp dword [DIX], NDESC
    jb next_desc
    cmp dword [ERRC], 0                     ; every error code was 0
    jne bad
    fstp st0
    fnstsw ax
    and eax, 0x3841                         ; the x87's stack is empty again, no invalid operation
    mov edx, [SUM]
    add eax, edx
    out DATA_PORT, eax
    mov eax, [CNT]
    out DATA_PORT, eax
    mov al, 0x01
    out STATUS_PORT, al
    hlt
bad:
    mov edi, [OFFS]
    mov eax, [LIM]
    out DATA_PORT, eax
    mov eax, [TYP]
    out DATA_PORT, eax
    mov eax, edi
    out DATA_PORT, eax
    mov eax, [SIX]
    out DATA_PORT, eax
    mov eax, [GOT]
    out DATA_PORT, eax
    mov eax, [REAX]
    out DATA_PORT, eax
    mov eax, [BASE + edi]
    out DATA_PORT, eax
    mov edx, [OFF2]
    mov eax, [BASE + edx]
    out DATA_PORT, eax
    mov al, 0xF1
    out STATUS_PORT, al
    hlt

outside:                                    ; CF = 1: one of the EDX bytes at offset EAX is outside the segment
    dec edx
    add edx, eax                            ; the last byte
    jc .yes
    cmp dword [TYP], 0
    jne .down
    cmp edx, [LIM]
    ja .yes
    clc
    ret
.down:
    cmp eax, [LIM]
    jbe .yes
    cmp dword [TYP], 2
    je .no
    cmp edx, 0xFFFF
    ja .yes
.no:
    clc
    ret
.yes:
    stc
    ret

h_gp:                                       ; #GP: the stub is left at its end
    push edx
    mov edx, [esp + 4]
    or [ERRC], edx
    mov edx, [RESUME]
    mov [esp + 8], edx
    mov dword [GOT], 1
    pop edx
    add esp, 4
    iretd
h_other:
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
    jmp $

%assign K 0
[SECTION .data align=4 follows=.text]
stubs:
__SECT__
; STUB size, EAX without a fault, the memory's dwords without a fault, {the instructions with the address AD}
%macro STUB 4+
%assign k 0
%rep 2
    align 4
%%e %+ k:
%if k
    %define AD gs:di
%else
    %define AD gs:edi
%endif
    BODY_%4
%%r %+ k:
    ret
[SECTION .data align=4 follows=.text]
    dd %%e %+ k, %%r %+ k, %1, %2, %3, k, 0
__SECT__
%assign K K + 1
%assign k k + 1
%endrep
%endmacro
%define NOM PAT, PAT
%macro BODY_LD 2
    mov %1, %2 [AD]
%endmacro
%macro BODY_ST 2
    mov %2 [AD], %1
%endmacro
%macro BODY_ADD 1
    add %1 [AD], 0x11
%endmacro
%macro BODY_XCHG 2
    xchg %2 [AD], %1
%endmacro
%macro BODY_PUSH 2
    push %2 [AD]
    pop %1
%endmacro
%macro BODY_MOVZX 1
    movzx eax, %1 [AD]
%endmacro
%macro BODY_CMP 2
    cmp %1 [AD], %2
%endmacro
%macro BODY_FLD 1
    fld %1 [AD]
    fstp st0
%endmacro
%macro BODY_FST 1
    fst %1 [AD]
%endmacro
%macro BODY_FILD 1
    fild %1 [AD]
    fstp st0
%endmacro
    STUB 1, 0x7777775A, {NOM}, LD al, byte
    STUB 2, 0x77775A5A, {NOM}, LD ax, word
    STUB 4, 0x5A5A5A5A, {NOM}, LD eax, dword
    STUB 1, 0x77775A77, {NOM}, LD ah, byte
    STUB 1, 0x77777777, {0x5A5A5AA5, PAT}, ST cl, byte
    STUB 2, 0x77777777, {0x5A5AA5A5, PAT}, ST cx, word
    STUB 4, 0x77777777, {0xA5A5A5A5, PAT}, ST ecx, dword
    STUB 1, 0x77777777, {0x5A5A5A6B, PAT}, ADD byte
    STUB 2, 0x77777777, {0x5A5A5A6B, PAT}, ADD word
    STUB 4, 0x77777777, {0x5A5A5A6B, PAT}, ADD dword
    STUB 4, 0x5A5A5A5A, {0x77777777, PAT}, XCHG eax, dword
    STUB 2, 0x77775A5A, {NOM}, PUSH ax, word
    STUB 4, 0x5A5A5A5A, {NOM}, PUSH eax, dword
    STUB 1, 0x0000005A, {NOM}, MOVZX byte
    STUB 2, 0x00005A5A, {NOM}, MOVZX word
    STUB 4, 0x77777777, {NOM}, CMP dword, 0x12345678
    STUB 4, 0x77777777, {NOM}, FLD dword
    STUB 8, 0x77777777, {NOM}, FLD qword
    STUB 2, 0x77777777, {NOM}, FILD word
    STUB 4, 0x77777777, {0x3F800000, PAT}, FST dword
    STUB 8, 0x77777777, {0x00000000, 0x3FF00000}, FST qword

NSTUB equ K

[SECTION .data align=4 follows=.text]
align 8, db 0
desctab:
    dd 0x00000, 0, 0x00001, 0, 0x00003, 0, 0x07FFF, 0, 0x0FFFD, 0, 0x0FFFE, 0, 0x0FFFF, 0
    dd 0x10000, 0, 0x10001, 0, 0x10002, 0, 0x10003, 0, 0x1FFFF, 0
    dd 0x00000, 1, 0x07FFF, 1, 0x0FFFB, 1, 0x0FFFE, 1
    dd 0x00000, 2, 0x07FFF, 2, 0x0FFFE, 2, 0x10000, 2
NDESC equ ($ - desctab) / 8
offtab:
    dd -4, -3, -2, -1, 0, 1, 2, 3, 0xFFFC, 0xFFFD, 0xFFFE, 0xFFFF, 0
NOFF  equ ($ - offtab) / 4
align 8, db 0
gdt:
    dq 0
    dw 0xFFFF, 0x0000                       ; 08h: 32-bit code, base 10000h
    db 0x01, 0x9B, 0xCF, 0x00
    dw 0xFFFF, 0x0000                       ; 10h: flat data
    db 0x00, 0x93, 0xCF, 0x00
    dw 0x0000, 0x0000                       ; 18h: the segment under test, base 50000h
    db 0x05, 0x93, 0x00, 0x00
gdt_end:
gdtr:
    dw gdt_end - gdt - 1
    dd CODEB + gdt
idtr:
    dw idt_end - idt - 1
    dd CODEB + idt
align 8, db 0
idt:
%assign v 0
%rep 0x20
%if v == 13
    dw h_gp, 0x08, 0x8E00, 0
%else
    dw h_other, 0x08, 0x8E00, 0
%endif
%assign v v + 1
%endrep
idt_end:
