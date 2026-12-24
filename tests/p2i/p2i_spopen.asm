; p2i_spopen: stack instructions behind one another and behind loads: the stack pointer's forwarding and the free place beside an open load (spopen).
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
; h_spopen: a store and the loads right behind it. A: 2 to 7 loads, one of them on the store's own bytes, on a line that is not in the cache,
; across two dwords, by the x87, on a page that is not there. B: a store into code, 0 to 8 loads, then a jump of every kind into the line
; that was written. C: a second store between the loads. D: other instructions between the loads. Words: the case, then a sum over the
; registers and the line written (A, C, D), or the register that the changed instruction loads (B)
    jmp near body
CURD equ 0x20700                            ; the case's line
BACK equ 0x20710
PTRV  equ 0x20720
FTMP equ 0x20730
PASSN equ 0x20740
%assign NN 0
%macro NEXTD 0                              ; the case's own two lines: DD (near) and DD + 40h (far)
    %assign NN NN + 1
    %assign DD 0x40000 + (NN * 0x80)
%endmacro
; the case's 32 dwords written anew (they stay in memory only), then the near line brought into the cache when bit 0 of EAX is set
prep:
    push eax
    mov edi, [CURD]
    mov ecx, 32
    mov eax, edi
    ror eax, 9
    xor eax, 0x5A17C3E9
.p: mov [edi], eax
    rol eax, 3
    add eax, 0x01234567
    add edi, 4
    dec ecx
    jnz .p
    pop eax
    test al, 1
    jz .c
    mov edi, [CURD]
    mov ecx, [edi]
    mov ecx, [edi + 12]
.c: fninit
    mov ebx, 0x0B0B0B0B
    mov ecx, 0x0C0C0C0C
    mov edx, 0x0D0D0D0D
    mov ebp, 0x0E0E0E0E
    mov esi, [CURD]
    mov edi, [CURD]
    mov eax, 0x81C2A3F4
    ret
sum:                                        ; all registers and the near line and the x87's top folded into one word
    pushad
    fnstsw ax
    test ax, 0x3800
    jz .e
    fistp dword [FTMP]
    mov eax, [FTMP]
    out DATA_PORT, eax
.e: mov esi, esp
    mov ecx, 8
    xor eax, eax
.l: rol eax, 5
    add eax, [esi]
    add esi, 4
    dec ecx
    jnz .l
    mov esi, [CURD]
    mov ecx, 32
.m: rol eax, 5
    add eax, [esi]
    add esi, 4
    dec ecx
    jnz .m
    out DATA_PORT, eax
    popad
    ret
; one load: place (its register), then its kind: 0 another dword of the near line, 1 the store's dword, 2 a byte of it, 3 its upper half with
; sign, 4 the far line, 5 across two dwords, 6 the x87, 7 a page that is not there, 8 an ALU form on the store's dword
%macro LOAD 2
  %if (%1) % 7 == 0
    %define RR ebx
  %elif (%1) % 7 == 1
    %define RR ecx
  %elif (%1) % 7 == 2
    %define RR edx
  %elif (%1) % 7 == 3
    %define RR ebp
  %elif (%1) % 7 == 4
    %define RR eax
  %elif (%1) % 7 == 5
    %define RR ebx
  %else
    %define RR ecx
  %endif
  %if %2 == 0
    mov RR, [DD + (((%1) * 4) & 4) + (((%1) * 8) & 0x20)]
  %elif %2 == 1
    mov RR, [DD + 8]
  %elif %2 == 2
    movzx RR, byte [edi + 9]
  %elif %2 == 3
    movsx RR, word [esi + 10]
  %elif %2 == 4
    mov RR, [edi + 0x44]
  %elif %2 == 5
    mov RR, [edi + 9]
  %elif %2 == 6
    fild dword [edi + 8]
  %elif %2 == 7
    mov RR, [0x7F010]
  %else
    add RR, [edi + 8]
  %endif
%endmacro
%macro STOR 1                               ; the store: a dword, a word, a byte
  %if (%1) % 4 == 0
    mov [edi + 8], eax
  %elif (%1) % 4 == 1
    mov [edi + 10], ax
  %elif (%1) % 4 == 2
    mov [edi + 9], al
  %else
    mov dword [edi + 8], 0x76543210
  %endif
%endmacro
%macro ENDS 1                               ; what comes behind the loads
  %if (%1) % 7 == 0
    nop
  %elif (%1) % 7 == 1
    mov [edi + 12], edx
    mov edx, [edi + 12]
  %elif (%1) % 7 == 2
    jmp short $+2
  %elif (%1) % 7 == 3
    add dword [edi + 8], 0x1111
  %elif (%1) % 7 == 4
    push dword [edi + 8]
    pop ebx
  %elif (%1) % 7 == 5
    mov [edi + 0x48], ebx
    mov ebx, [edi + 0x48]
  %else
    mov [edi + 8], ecx
    mov ecx, [edi + 8]
  %endif
%endmacro
%macro CASEA 4                              ; loads, the special one's place, its kind, a number that chooses the rest
    BEGIN
    NEXTD
    mov dword [CURD], DD
    mov dword [PASSN], 2
%%o:
    mov eax, (%4 % 5) != 0
    call prep
    mov dword [ss:RESUME], %%r
    jmp short %%s
    align 16
%%s:
    STOR %4
  %assign %%k 0
  %rep %1
    %if %%k == %2
      LOAD %%k, %3
    %else
      LOAD %%k, 0
    %endif
    %assign %%k %%k + 1
  %endrep
    ENDS %4
%%r:
    dec dword [PASSN]
    jnz near %%o
    call sum
%endmacro
; B: loads, kind of jump, 1: the target was run before, the target's place in its line
%macro CASEB 4
    BEGIN
    mov dword [ss:RESUME], %%r
    mov dword [PASSN], 2
    jmp near %%go
    align 16
    times %4 nop
%%t:
    mov ebx, 0x33221100 + %1
    ret
%%go:
  %if %3
    call %%t
  %endif
    mov eax, [0x40000]
    mov eax, [0x40008]
    mov edi, CODE_BASE + %%t + 1
    imul eax, dword [PASSN], 0x01020304
    add eax, 0x5A000000 + (%2) * 0x100 + (%1) * 0x10 + (%3)
    mov dword [PTRV], %%t
    push dword %%r
  %if %2 == 2
    push dword %%t
  %elif %2 == 4
    mov edx, %%t
  %endif
    cmp eax, eax
    jmp short $+2
  %if (%4) & 1
    mov [edi + 1], al
  %elif (((%4) + 1) & 3) == 0
    mov [edi], eax
  %else
    mov [edi], al
  %endif
  %assign %%k 0
  %rep %1
    %if %%k & 1
    mov ecx, [0x40000 + ((%%k * 4) & 12)]
    %else
    mov ebp, [0x40000 + ((%%k * 4) & 12)]
    %endif
    %assign %%k %%k + 1
  %endrep
  %if %2 == 0
    jmp near %%t
  %elif %2 == 1
    call %%t
    add esp, 4
    jmp short %%r
  %elif %2 == 2
    ret
  %elif %2 == 3
    jz near %%t
  %elif %2 == 4
    jmp edx
  %elif %2 == 5
    jmp dword [PTRV]
  %else
    jnz near %%r
    jmp short %%u
    nop
%%u:
    jmp near %%t
  %endif
%%r:
    OUTR ebx
    dec dword [PASSN]
    jnz near %%go
%endmacro
; a loop that changes an instruction at its own top: %1 loads behind the store
%macro CASEL 1
    BEGIN
    mov dword [ss:RESUME], %%r
    mov edx, 5
    mov edi, CODE_BASE + %%t + 1
    xor esi, esi
    mov eax, [0x40000]
    jmp short %%t
    align 16
%%t:
    mov ebx, 0x44000000
    add esi, ebx
    dec edx
    mov [edi], dl
  %assign %%k 0
  %rep %1
    %if %%k & 1
    mov ecx, [0x40000 + ((%%k * 4) & 12)]
    %else
    mov ebp, [0x40000 + ((%%k * 4) & 12)]
    %endif
    %assign %%k %%k + 1
  %endrep
    jnz near %%t
%%r:
    OUTR esi
%endmacro
; a store into the code that follows a row of %1 loads: the prefetch reads that line on its own while the store still waits; then a jump into it
%macro CASEP 2                              ; loads, the store's place in its line
    BEGIN
    mov dword [ss:RESUME], %%r
    mov dword [PASSN], 3
    xor esi, esi
%%go:
    mov edi, CODE_BASE + %%t + 1
    imul eax, dword [PASSN], 0x01020304
    mov ebx, [0x40000]
    mov ebx, [0x40008]
    jmp near %%s
    align 16
    times %2 nop
%%s:
    mov [edi], al
  %assign %%k 0
  %rep %1
    %if %%k & 1
    mov ecx, [0x40000 + ((%%k * 4) & 12)]
    %else
    mov ebp, [0x40000 + ((%%k * 4) & 12)]
    %endif
    %assign %%k %%k + 1
  %endrep
    jmp near %%t
%%t:
    mov ebx, 0x33221100
%%r:
    rol esi, 7
    add esi, ebx
    dec dword [PASSN]
    jnz near %%go
    OUTR esi
%endmacro
%macro CASEC 3                              ; loads, second store (0 the same dword, 1 a byte of it, 2 the next dword, 3 the far line), loads
    BEGIN
    NEXTD
    mov dword [CURD], DD
    mov dword [PASSN], 2
%%o:
    mov eax, 1
    call prep
    mov dword [ss:RESUME], %%r
    jmp short %%s
    align 16
%%s:
    mov [edi + 8], eax
  %assign %%k 0
  %rep %1
    LOAD %%k, (%%k & 1)
    %assign %%k %%k + 1
  %endrep
  %if %2 == 0
    mov [edi + 8], esi
  %elif %2 == 1
    mov [edi + 11], al
  %elif %2 == 2
    mov [edi + 12], ax
  %else
    mov [edi + 0x44], eax
  %endif
  %rep %3
    %if %2 == 3
    LOAD %%k, 4
    %elif %2 == 2
    mov ebx, [edi + 12]
    %else
    LOAD %%k, 1
    %endif
    %assign %%k %%k + 1
  %endrep
%%r:
    dec dword [PASSN]
    jnz near %%o
    call sum
%endmacro
%macro CASED 2+                             ; loads in front and behind, the instruction between them
    BEGIN
    NEXTD
    mov dword [CURD], DD
    mov dword [PASSN], 2
%%o:
    mov eax, 1
    call prep
    mov dword [DD + 0x20], DD + 8
    mov dword [DD + 0x24], 0x10
    mov dword [ss:RESUME], %%r
    push dword [DD + 0x20]
    mov ebx, [DD + 0x20]
    jmp short %%s
    align 16
%%s:
    mov [edi + 8], eax
  %assign %%k 1
  %rep %1
    LOAD %%k, 0
    %assign %%k %%k + 1
  %endrep
    %2
  %rep 3
    LOAD %%k, (%%k & 1)
    %assign %%k %%k + 1
  %endrep
%%r:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov esp, 0x38000
    cld
    dec dword [PASSN]
    jnz near %%o
    call sum
%endmacro
%macro INAL 0
    in al, 0x61
    mov al, 7
%endmacro
body:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov dword [PTAB + 0x7F * 4], 0          ; a page that is not there
    mov eax, cr3
    mov cr3, eax
    ; ---- A
%assign QN 0
%macro ALLA 1
  %assign %%p 0
  %rep %1
    %assign %%h 0
    %rep 9
      CASEA %1, %%p, %%h, QN
      %assign QN QN + 1
      %assign %%h %%h + 1
    %endrep
    %assign %%p %%p + 1
  %endrep
%endmacro
    ALLA 2
    ALLA 3
    ALLA 4
    ALLA 5
    ALLA 7
    ; ---- C
%macro ALLC 1
  %assign %%s 0
  %rep 4
    CASEC %1, %%s, 1
    CASEC %1, %%s, 3
    CASEC %1, %%s, 5
    %assign %%s %%s + 1
  %endrep
%endmacro
    ALLC 1
    ALLC 2
    ALLC 3
    ALLC 4
    ALLC 6
    ; ---- D
%macro ALLD 1+
    CASED 2, %1
    CASED 3, %1
    CASED 5, %1
%endmacro
    ALLD pop ebx
    ALLD push ebx
    ALLD push dword [edi + 8]
    ALLD lodsd
    ALLD movsd
    ALLD stosd
    ALLD xchg [edi + 8], ebp
    ALLD inc dword [edi + 8]
    ALLD bts dword [edi + 8], 5
    ALLD cmp dword [edi + 8], 0x81C2A3F4
    ALLD imul ebx, [edi + 8]
    ALLD fild dword [edi + 8]
    ALLD fld dword [edi + 8]
    ALLD fild qword [edi + 8]
    ALLD fist dword [edi + 8]
    ALLD les ebx, [edi + 0x20]
    ALLD lfs ecx, [edi + 0x20]
    ALLD mov ds, [edi + 0x24]
    ALLD mov cr2, ebx
    ALLD INAL
    ALLD call near $+5
    ALLD wbinvd
    ALLD std
    ALLD not dword [edi + 0x48]
    ALLD jmp short $+2

    mov al, 1
    out STATUS_PORT, al
    hlt
